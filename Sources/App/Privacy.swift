import AppKit
import Common
import Core
import Platform

/// The private windows (`window private`). The real window is out of sight (`LayerSpaces`), so no recording can show it, and a
/// picture that recordings leave out stands at its place. Its menus and popups are in the same Space, so they are out of sight
/// too, and each gets a picture as well. `ManagedWindow.isPrivate` says which windows are private.
@MainActor
final class PrivacyController {
    private struct Item {
        let mirror: PrivateMirror
        /// `nil` when macOS stopped the picture.
        var capture: LiveCapture?
        var pixels: CGSize = .zero
        /// The size at the last look: the capture takes a new size when it stays, as each change stops the picture for a moment.
        var seen: CGSize = .zero
    }

    private static let fps = 60
    /// How many ticks pass between two looks at all windows. Such a look holds up the window server and this thread.
    private static let ticksPerLook = 4
    /// The window level of a menu.
    private static let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))

    private unowned let manager: WindowManager
    private var items: [WindowID: Item] = [:]
    /// The private window that each picture belongs to: its own, or the one whose menu or popup it is.
    private var owners: [WindowID: WindowID] = [:]
    private var withMenu: Set<WindowID> = []
    /// The window that a button went down on: it gets the events until the button comes up.
    private var pressed: WindowID?
    private var timer: Timer?
    private var reading = false
    private var ticks = 0
    var onProblem: (String) -> Void = { _ in }
    /// There is a private window, or none any more: the mouse has to be followed.
    var onActive: (Bool) -> Void = { _ in }

    init(manager: WindowManager) { self.manager = manager }

    func command(_ words: [String], _ id: WindowID) -> ServerAnswer {
        let action = words.first ?? "toggle"
        guard words.count <= 1, ["on", "off", "toggle"].contains(action) else {
            return fail("window private takes on, off or toggle", 2, usage: "window private")
        }
        let isPrivate = manager.windows[id]?.isPrivate == true
        if action == "off" || (action == "toggle" && isPrivate) {
            manager.setPrivate(id, false)
            // It comes back behind the windows of its desktop, after a moment.
            if manager.focused == id {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak manager] in
                    MainActor.assumeIsolated { if manager?.focused == id { manager?.focus(id, warpMouse: false) } }
                }
            }
            return ok()
        }
        guard LayerSpaces.canHide else { return fail("this version of macOS does not let wm hide a window from recordings") }
        guard ThumbnailService.hasPermission else {
            ThumbnailService.requestOnce()
            return fail("window private needs the Screen Recording permission", 1, hint: "allow wm in System Settings > Privacy & Security > Screen Recording")
        }
        manager.pip.close(id)
        manager.setPrivate(id, true)
        // `on` again brings back a picture that macOS stopped.
        if let item = items[id], item.capture == nil { startCapture(id) }
        return ok()
    }

    /// The windows that become private get their picture before they go out of sight, so that they do not blink.
    func prepare(_ ids: [WindowID]) {
        for id in ids where items[id] == nil {
            let item = Item(mirror: PrivateMirror())
            items[id] = item
            owners[id] = id
            guard let image = ThumbnailService.picture(of: id) else { continue }
            item.mirror.draw(image)
            let stacking = WindowList.onScreen()
            if let window = stacking.first(where: { $0.id == id }) { place(id, window, front: front(of: window, in: stacking)) }
        }
    }

    /// Puts the pictures where the windows are now, and follows them for as long as there is a private window.
    func update() { update(WindowList.onScreen()) }

    /// Where the event at `point` goes: to the real window, when `point` is on a picture. `nil` leaves the event alone.
    func redirect(_ point: CGPoint, _ kind: EventTap.PointerKind) -> CGPoint? {
        guard !items.isEmpty else { return nil }
        let target = pressed ?? windowUnder(point)
        if kind == .down { pressed = target }
        if kind == .up { pressed = nil }
        guard let target, let shift = LayerSpaces.shift(of: target),
              PrivateShift.movesEvent(isPointerMove: kind == .move, menuIsOpen: withMenu.contains(target)) else { return nil }
        return CGPoint(x: point.x + shift.dx, y: point.y + shift.dy)
    }

    /// The private window whose picture is in front at `point`. macOS knows best: it sees which windows let a click through.
    private func windowUnder(_ point: CGPoint) -> WindowID? {
        let number = NSWindow.windowNumber(at: Displays.cocoaRect(CGRect(origin: point, size: .zero)).origin, belowWindowWithWindowNumber: 0)
        return items.first { $0.value.mirror.number == number }.flatMap { owners[$0.key] }
    }

    /// Reads the windows off the main thread: the window server can take some milliseconds to answer, and the keys wait for the
    /// main thread.
    private func follow() {
        ticks += 1
        guard ticks % Self.ticksPerLook == 0 else { return followFrames() }
        guard !reading else { return }
        reading = true
        Task { @MainActor in
            let stacking = await Task.detached(priority: .high) { WindowList.onScreen() }.value
            reading = false
            update(stacking)
        }
    }

    /// Between two looks: the picture stays on a window that moves.
    private func followFrames() {
        for (id, item) in items where owners[id] == id && LayerSpaces.shift(of: id) != nil {
            guard let frame = WindowList.ownFrame(of: id) else { continue }
            manager.keepOutOfView(id, at: frame.origin)
            item.mirror.move(to: frame)
        }
    }

    private func update(_ stacking: [WindowList.Entry]) {
        let wanted = manager.windows.filter(\.value.isPrivate).keys.filter { LayerSpaces.shift(of: $0) != nil }
        var alive = Set(wanted)
        withMenu = []
        for id in wanted {
            guard let window = stacking.first(where: { $0.id == id }) else {
                items[id]?.mirror.hide()
                continue
            }
            manager.keepOutOfView(id, at: window.frame.origin)
            owners[id] = id
            let parts = stacking.filter { $0.pid == window.pid && $0.id != id && LayerSpaces.isBeside(id, $0.id) }
            let front = front(of: window, in: stacking, without: parts.map(\.id))
            place(id, window, front: front)
            for part in parts {
                guard let frame = WindowList.ownFrame(of: part.id) else { continue }
                var moved = part
                moved.frame = frame
                alive.insert(part.id)
                owners[part.id] = id
                if part.layer == Self.menuLayer { withMenu.insert(id) }
                place(part.id, moved, front: front)
            }
        }
        for (id, item) in items where !alive.contains(id) {
            item.capture?.stop()
            if owners[id] == id, manager.windows[id] != nil {
                // The picture stays until the real window is back at its place, or there would be a hole for a moment.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { item.mirror.hide() } }
            } else {
                item.mirror.hide()
            }
            items[id] = nil
            owners[id] = nil
        }
        setFollowing(!wanted.isEmpty)
    }

    /// The windows that cover `window`, from the front to the back. Its own menus and popups do not count.
    private func front(of window: WindowList.Entry, in stacking: [WindowList.Entry], without parts: [WindowID] = []) -> [WindowID] {
        stacking.prefix { $0.id != window.id }.filter { $0.layer == window.layer && !parts.contains($0.id) }.map(\.id)
    }

    private func place(_ id: WindowID, _ window: WindowList.Entry, front: [WindowID]) {
        // The pixels say that a capture was tried: one that macOS stopped starts again only when the user asks.
        let isNew = items[id].map { $0.capture == nil && $0.pixels == .zero } ?? true
        let item = items[id] ?? Item(mirror: PrivateMirror())
        items[id] = item
        item.mirror.show(
            at: window.frame, layer: window.layer, front: front, owner: owners[id].flatMap { $0 == id ? nil : items[$0]?.mirror })
        guard LayerSpaces.shift(of: owners[id] ?? id) != nil else { return }
        let pixels = CGSize(width: window.frame.width * item.mirror.scale, height: window.frame.height * item.mirror.scale)
        let settled = isNew || item.seen == pixels
        items[id]?.seen = pixels
        if pixels != item.pixels, settled {
            items[id]?.pixels = pixels
            item.capture?.resize(pixels: pixels, fps: Self.fps)
        }
        if isNew { startCapture(id) }
    }

    private func setFollowing(_ on: Bool) {
        guard on != (timer != nil) else { return }
        onActive(on)
        guard on else {
            timer?.invalidate()
            timer = nil
            pressed = nil
            return
        }
        let new = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
        // Common: a menu of wm that is open must not stop the pictures.
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    private func startCapture(_ id: WindowID) {
        guard let item = items[id] else { return }
        let mirror = item.mirror, pixels = item.pixels
        let capture = LiveCapture(
            window: id, content: .windowOnly, onFrame: { mirror.draw($0) }, onStop: { [weak self] in self?.lost(id, "macOS stopped the picture") })
        items[id]?.capture = capture
        Task { @MainActor in
            let started = await capture.start(pixels: pixels, fps: Self.fps)
            guard let current = items[id], current.capture === capture else { return }
            if !started {
                lost(id, "cannot capture the window")
            } else if current.pixels != pixels {
                // The window took another size while the capture started.
                capture.resize(pixels: current.pixels, fps: Self.fps)
            }
        }
    }

    /// The last picture stays. A menu that closed ends its picture too: that is no problem to tell.
    private func lost(_ id: WindowID, _ reason: String) {
        guard items[id] != nil else { return }
        items[id]?.capture = nil
        guard manager.windows[id] != nil else { return }
        Log.write(.error, "private window \(id): \(reason)", source: "private")
        onProblem("Private window: \(reason). `window private on` starts it again, `off` shows the window")
    }
}
