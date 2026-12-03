import Common
import Core
import CoreGraphics
import Foundation
import Platform

/// The window animation with pictures (`animations.windows.pictures`): the windows are captured, their pictures cover them,
/// the real windows jump to their places underneath, and the pictures slide there. A change that arrives during a slide turns
/// the pictures to the new places.
@MainActor
final class PictureSlides {
    private enum Phase { case idle, capturing, sliding }

    /// A capture that takes longer than this (in seconds) is given up: the windows jump.
    private static let captureLimit = 0.3
    /// How long (in seconds) the pictures are on screen before the real windows move, and how long the apps get to draw after.
    private static let settle = 0.034, redraw = 0.05
    /// The seconds of the fade of a switch (Reduce Motion), the time that macOS takes for its own.
    private static let fadeTime = 0.25

    private unowned let manager: WindowManager
    private let camera = ThumbnailService()
    private var phase = Phase.idle
    private var generation = 0
    private var overlays: [UInt32: SlideOverlay] = [:]
    /// The desktop picture of each monitor, taken again after each slide.
    private var backdrops: [UInt32: CGImage] = [:]
    /// The last full picture of each window of the layouts that show, for a window that is off screen when a slide starts.
    private var kept: [WindowID: CGImage] = [:]
    private var end: DispatchWorkItem?
    private var warned = false
    /// Set while a switch of workspace shows (`transition`): where the pictures of the windows that leave go, the spring of the
    /// switch and whether it fades instead of sliding.
    private var switching: (destinations: [WindowID: CGRect], rate: Double, fade: Bool)?

    init(manager: WindowManager) { self.manager = manager }

    /// The pictures cover the windows, or are about to.
    var isActive: Bool { phase != .idle }

    /// Whether pictures can be taken. The first time they cannot, it asks for the permission.
    func isAllowed() -> Bool {
        guard !ThumbnailService.hasPermission else { return true }
        ThumbnailService.requestOnce()
        if !warned {
            warned = true
            Log.write(.warn, "animations.windows.pictures needs the Screen Recording permission: the windows move live", source: "pictures")
        }
        return false
    }

    /// For a relayout that moved the animator from `from` to its targets. `eligible`: the same windows show as before and they
    /// may slide as pictures. Returns `true` when the real windows must wait: this sends their frames later.
    func relayout(from: [WindowID: CGRect], eligible: Bool) -> Bool {
        guard eligible else {
            cancel()
            return false
        }
        switch phase {
        case .capturing:
            return true
        case .sliding:
            addNewcomers(from: from)
            slide()
            return false
        case .idle:
            let moves = manager.monitors.contains { monitor in
                PictureSlide.shown(from: from, to: targets(), in: monitor.workArea).values.contains { $0.from != $0.to }
            }
            guard moves else { return false }
            begin(from: from)
            return true
        }
    }

    /// Takes the pictures away. The caller sends the frames of the real windows.
    func cancel() {
        guard phase != .idle else { return }
        generation += 1
        phase = .idle
        switching = nil
        end?.cancel()
        end = nil
        for overlay in overlays.values { overlay.hide() }
    }

    /// For a switch of workspace or special workspace: the pictures of the windows that leave slide out and those of the windows
    /// that come in slide in, so the whole screen moves, as a Space does. With `fade` they do not move: the old ones fade out and the
    /// new ones fade in (Reduce Motion). `moves` are the pictures of each monitor, `real` is where each window is now and `incoming`
    /// are the windows that come in. Returns `true` when the real windows must wait: this sends their frames later.
    func transition(
        _ stages: [(monitor: Monitor, moves: [WindowID: PictureSlide.Move])], real: [WindowID: CGRect], incoming: Set<WindowID>,
        rate: Double, fade: Bool
    ) -> Bool {
        cancel()
        phase = .capturing
        generation += 1
        let current = generation
        switching = (stages.reduce(into: [:]) { $0.merge($1.moves.mapValues(\.to)) { $1 } }, rate, fade)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.captureLimit) { [weak self] in
            MainActor.assumeIsolated { self?.giveUp(current, "the capture took too long") }
        }
        Task { @MainActor in
            let stacking = WindowList.stacking()
            var wanted: [WindowID: CGRect] = [:]
            for stage in stages { for id in stage.moves.keys { wanted[id] = real[id] ?? stage.moves[id]?.from } }
            async let taken = take(wanted)
            for stage in stages where backdrops[stage.monitor.id] == nil {
                backdrops[stage.monitor.id] = await camera.backdrop(display: stage.monitor.id)
            }
            let (shots, _) = await taken
            guard current == generation else { return }
            let missing = wanted.keys.filter { manager.windows[$0] != nil && shots[$0] == nil }
            guard missing.isEmpty, stages.allSatisfy({ backdrops[$0.monitor.id] != nil }) else {
                return giveUp(current, "no picture of \(missing.isEmpty ? "the desktop" : "windows \(missing)")")
            }
            var order = stacking.map(\.id).reversed() as [WindowID]
            if let focused = manager.focused { order = order.filter { $0 != focused } + [focused] }
            for stage in stages {
                guard let backdrop = backdrops[stage.monitor.id] else { continue }
                let unlisted = stage.moves.keys.filter { !order.contains($0) }.sorted()
                let pictures = (unlisted + order).compactMap { id -> SlideOverlay.Picture? in
                    guard let move = stage.moves[id], let shot = shots[id] else { return nil }
                    return SlideOverlay.Picture(
                        id: id, image: shot.image, frame: move.from, patch: shot.patch, opacity: fade && incoming.contains(id) ? 0 : 1)
                }
                let overlay = overlays[stage.monitor.id] ?? SlideOverlay()
                overlays[stage.monitor.id] = overlay
                overlay.show(area: stage.monitor.workArea, screen: stage.monitor.frame, backdrop: backdrop, pictures: pictures)
            }
            manager.updateBorder()
            manager.updateTabIndicator()
            try? await Task.sleep(for: .seconds(Self.settle))
            guard current == generation else { return }
            phase = .sliding
            manager.applier.send(manager.animator.frames, windows: manager.windows)
            if fade {
                let opacities = Dictionary(uniqueKeysWithValues: wanted.keys.map { ($0, Float(incoming.contains($0) ? 1 : 0)) })
                for overlay in overlays.values { overlay.fade(to: opacities, duration: Self.fadeTime) }
            }
            slide()
        }
        return true
    }

    private func targets() -> [WindowID: CGRect] {
        manager.animator.frames.filter { manager.isOnScreen($0.key) }
    }

    private func begin(from: [WindowID: CGRect]) {
        phase = .capturing
        generation += 1
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.captureLimit) { [weak self] in
            MainActor.assumeIsolated { self?.giveUp(current, "the capture took too long") }
        }
        let started = ProcessInfo.processInfo.systemUptime
        Task { @MainActor in
            // Every window of another app that is in front of the desktop shows as a picture, the ones wm does not manage too.
            let stacking = WindowList.stacking()
            let others = Dictionary(
                stacking.filter { manager.windows[$0.id] == nil }.map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
            let before = from.merging(others) { mine, _ in mine }
            var shots: [WindowID: Shot] = [:]
            var counts = (screen: 0, earlier: 0, capture: 0)
            // Also the windows of other workspaces: their last picture is what slides in when the workspace comes back.
            kept = kept.filter { manager.windows[$0.key] != nil }
            var stages: [(monitor: Monitor, shown: [WindowID: PictureSlide.Move])] = []
            // Twice: a change that arrives during the first capture can bring another window in sight.
            for _ in 0..<2 {
                let after = targets().merging(others) { mine, _ in mine }
                // Only a monitor on which something moves gets covered.
                stages = manager.monitors.map { ($0, PictureSlide.shown(from: before, to: after, in: $0.workArea)) }
                    .filter { $0.1.values.contains { $0.from != $0.to } }
                var wanted: [WindowID: CGRect] = [:]
                for stage in stages { for (id, move) in stage.shown where shots[id] == nil { wanted[id] = move.from } }
                async let taken = take(wanted)
                for monitor in manager.monitors where backdrops[monitor.id] == nil {
                    backdrops[monitor.id] = await camera.backdrop(display: monitor.id)
                }
                let (new, sources) = await taken
                shots.merge(new) { _, new in new }
                counts = (counts.screen + sources.screen, counts.earlier + sources.earlier, counts.capture + sources.capture)
                guard current == generation else { return }
            }
            let missing = stages.flatMap { $0.shown.keys }.filter { manager.windows[$0] != nil && shots[$0] == nil }
            guard missing.isEmpty, stages.allSatisfy({ backdrops[$0.monitor.id] != nil }) else {
                return giveUp(current, "no picture of \(missing.isEmpty ? "the desktop" : "windows \(missing)")")
            }
            // From the back to the front; the focused window is raised while the pictures show, so it goes on top.
            var order = stacking.map(\.id).reversed() as [WindowID]
            if let focused = manager.focused { order = order.filter { $0 != focused } + [focused] }
            for stage in stages {
                guard let backdrop = backdrops[stage.monitor.id] else { continue }
                let unlisted = stage.shown.keys.filter { !order.contains($0) }.sorted()
                let pictures = (unlisted + order).compactMap { id -> SlideOverlay.Picture? in
                    guard let move = stage.shown[id], let shot = shots[id] else { return nil }
                    return SlideOverlay.Picture(id: id, image: shot.image, frame: move.from, patch: shot.patch)
                }
                let overlay = overlays[stage.monitor.id] ?? SlideOverlay()
                overlays[stage.monitor.id] = overlay
                overlay.show(area: stage.monitor.workArea, screen: stage.monitor.frame, backdrop: backdrop, pictures: pictures)
            }
            manager.updateBorder()
            manager.updateTabIndicator()
            let took = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
            Log.write(
                .debug, "pictures of \(shots.count) windows in \(took) ms: \(counts.screen) from the screen, \(counts.earlier) earlier, \(counts.capture) captured",
                source: "pictures")
            try? await Task.sleep(for: .seconds(Self.settle))
            guard current == generation else { return }
            phase = .sliding
            manager.applier.send(manager.animator.frames, windows: manager.windows)
            slide()
        }
    }

    private struct Shot {
        let image: CGImage
        var patch: SlideOverlay.Patch?
    }

    /// A picture of each window as it is at its frame: the fast way for what is on screen, an earlier picture for what is not,
    /// and a full capture for the rest.
    private func take(_ frames: [WindowID: CGRect]) async -> ([WindowID: Shot], (screen: Int, earlier: Int, capture: Int)) {
        let screens = manager.monitors.map(\.frame)
        let sources = Dictionary(uniqueKeysWithValues: frames.map { id, frame in
            let size = kept[id].map { CGSize(width: $0.width, height: $0.height) }
            return (id, PictureSlide.source(of: frame, screens: screens, earlier: size))
        })
        let onScreen = sources.filter { $0.value != .capture && $0.value != .earlier(visible: nil) }.map(\.key)
        let rest = frames.filter { sources[$0.key] == .capture }.mapValues(\.size)
        async let quick = camera.screenPictures(onScreen)
        async let full = camera.pictures(rest)
        let (seen, captured) = await (quick, full)
        var shots: [WindowID: Shot] = [:]
        var counts = (screen: 0, earlier: 0, capture: captured.count)
        for (id, image) in captured { shots[id] = Shot(image: image) }
        var failed: [WindowID: CGSize] = [:]
        for (id, source) in sources {
            switch source {
            case .screen:
                if let image = seen[id], PictureSlide.fits(CGSize(width: image.width, height: image.height), frames[id]!.size) {
                    shots[id] = Shot(image: image)
                    counts.screen += 1
                } else {
                    failed[id] = frames[id]!.size
                }
            case let .earlier(visible):
                guard let image = kept[id] else { continue }
                var shot = Shot(image: image)
                if let visible, let part = seen[id], PictureSlide.fits(CGSize(width: part.width, height: part.height), visible.size) {
                    shot.patch = SlideOverlay.Patch(image: part, frame: visible)
                }
                shots[id] = shot
                counts.earlier += 1
            case .capture:
                continue
            }
        }
        if !failed.isEmpty {
            for (id, image) in await camera.pictures(failed) {
                shots[id] = Shot(image: image)
                counts.capture += 1
            }
        }
        for (id, shot) in shots { kept[id] = shot.image }
        return (shots, counts)
    }

    private func slide() {
        let animations = manager.settings.animations
        let rate = switching?.rate ?? manager.animator.rate
        let duration = switching?.fade == true ? Self.fadeTime : PictureSlide.duration(rate: rate)
        // The windows that leave are no longer in the layout: their pictures go where the switch sends them.
        var frames = targets()
        if let switching { frames.merge(switching.destinations) { live, _ in live } }
        var turned = false
        for overlay in overlays.values {
            turned = overlay.slide(to: frames, rate: rate, fps: animations.fps, duration: duration) || turned
        }
        // A relayout that moves nothing must not make the pictures stay longer.
        guard turned || end == nil else { return }
        end?.cancel()
        finish(generation, after: duration, patience: 30)
    }

    /// A window that a change during the slide brings in sight gets a picture as soon as there is one.
    private func addNewcomers(from: [WindowID: CGRect]) {
        let current = generation
        for monitor in manager.monitors {
            guard let overlay = overlays[monitor.id] else { continue }
            let new = PictureSlide.shown(from: from, to: targets(), in: monitor.workArea).filter { !overlay.has($0.key) }
            guard !new.isEmpty else { continue }
            Task { @MainActor in
                let (shots, _) = await take(new.mapValues(\.from))
                guard current == generation else { return }
                for (id, shot) in shots {
                    overlay.add(SlideOverlay.Picture(id: id, image: shot.image, frame: new[id]!.from, patch: shot.patch))
                }
                slide()
            }
        }
    }

    /// Takes the pictures away when they have arrived, the frames are written (`patience` tries of 16 ms at most) and the
    /// apps had time to draw.
    private func finish(_ current: Int, after delay: Double, patience: Int, drawn: Bool = false) {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, current == self.generation else { return }
                if patience > 0, self.manager.windows.keys.contains(where: self.manager.applier.isBusy) {
                    return self.finish(current, after: 0.016, patience: patience - 1)
                }
                guard drawn else { return self.finish(current, after: Self.redraw, patience: 0, drawn: true) }
                self.cancel()
                self.manager.updateBorder()
                self.manager.updateTabIndicator()
                self.manager.updateDim()
                self.refreshBackdrops()
                self.refreshKept()
            }
        }
        end = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func giveUp(_ current: Int, _ reason: String) {
        guard current == generation, phase == .capturing else { return }
        Log.write(.debug, "the windows jump: \(reason)", source: "pictures")
        cancel()
        manager.applier.send(manager.animator.frames, windows: manager.windows)
        manager.updateBorder()
        manager.updateTabIndicator()
        refreshBackdrops()
    }

    /// The windows that a slide left partly or fully off screen get a new picture now, so the one for the next slide is recent.
    private func refreshKept() {
        let screens = manager.monitors.map(\.frame)
        let sizes = targets().filter { PictureSlide.source(of: $0.value, screens: screens, earlier: nil) == .capture }.mapValues(\.size)
        let current = generation
        Task { @MainActor in
            let images = await camera.pictures(sizes)
            guard current == generation else { return }
            kept.merge(images) { _, new in new }
        }
    }

    private func refreshBackdrops() {
        let ids = manager.monitors.map(\.id)
        Task { @MainActor in
            for id in ids { if let image = await camera.backdrop(display: id) { backdrops[id] = image } }
        }
    }
}
