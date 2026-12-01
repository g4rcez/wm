import AppKit
import Common
import Core
import Platform

/// Opens the menu of a real icon of the menu bar under the node of a bar that shows it. macOS opens a menu under the real
/// icon and has no API to move either, so, while the native menu bar is covered, the real icon goes to the place of the
/// node first: the width of wm's own icon moves the icons left of it to the x of the node. An icon that this cannot reach
/// stays where it is, and its menu opens there. wm never moves the pointer: it clicks where the pointer is when that is on
/// the real icon, else it sends the click to the app alone, else it presses the icon through Accessibility.
/// wm's icon gets its width back when the menu closes (a popover follows its icon while it is open).
@MainActor
final class NativeMenu {
    /// Lets clicks go through the bars and the cover to the real icons, or stops it.
    var passThrough: (Bool) -> Void = { _ in }
    /// The width of wm's own icon; `nil` is its own width.
    var setLength: (CGFloat?) -> Void = { _ in }
    private var restore: Task<Void, Never>?
    private var lengthSet = false
    private var opening = false
    /// Apps learn the place of their icon a moment after it moves back.
    private var settled = Date.distantPast
    /// Real icons are not at their own place now, or apps do not know it yet.
    var isMoving: Bool { opening || lengthSet || Date() < settled }
    /// When the button of the click that asks for the next menu came up: the log gives the time of each step from there.
    var clickedAt: Date?
    /// Apps that open their menu on a press and not on a click sent to them.
    private var pressFirst: Set<String> = []

    /// The width of wm's icon that moves an icon left of it from `iconX` to `anchorX`: each point that wm's icon grows moves
    /// the icon one point left. Below 0, a narrower wm icon cannot take the icon that far right.
    nonisolated static func length(ownWidth: CGFloat, iconX: CGFloat, anchorX: CGFloat) -> CGFloat {
        ownWidth + iconX - anchorX
    }

    /// Opens the menu of the first of `ids` that is in the menu bar, as a click on it does. With `anchorX`, it opens there.
    /// `false` when there is none.
    func open(_ ids: [String], anchorX: CGFloat?, right: Bool) async -> Bool {
        restore?.cancel()
        opening = true
        defer { opening = false }
        let start = clickedAt ?? Date()
        clickedAt = nil
        var steps: [String] = []
        func step(_ name: String) { steps.append("\(name) \(Int(Date().timeIntervalSince(start) * 1000))") }
        step("asked")
        let extras = await Task.detached { MenuExtras.list(for: ids) }.value
        step("listed")
        // One that macOS shows now wins over one that it hid.
        let found = ids.compactMap { id in extras.first { $0.id == id } }
        guard var target = found.first(where: { $0.window != nil }) else {
            finish()
            // macOS hid it for room: only Accessibility reaches it.
            guard let hidden = found.first else { return false }
            let id = hidden.id
            return await Task.detached { MenuExtras.press([id]) }.value
        }
        // Control Center and the clock stay right of wm's icon: they cannot move. Nor can an icon that only a drag would
        // take to the anchor, since a drag moves the pointer.
        if let anchorX, let own = extras.first(where: { $0.id == MenuExtras.ownID && $0.window != nil }),
           target.frame.maxX <= own.frame.maxX - 4,
           Self.length(ownWidth: own.frame.width, iconX: target.frame.minX, anchorX: anchorX) >= -1 {
            target = await align(target, own: own, anchorX: anchorX)
            step("aligned")
        }
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: target.app).first?.processIdentifier
        let before = Self.overlays(app)
        if let pointer = CGEvent(source: nil)?.location, target.frame.insetBy(dx: 2, dy: 2).contains(pointer) {
            passThrough(true)
            // The window server takes a moment to let clicks through the bars; a click before lands on the bar.
            try? await Task.sleep(for: .milliseconds(60))
            _ = MenuExtras.clickAtPointer(on: target.frame, right: right)
            step("clicked")
            // The events must reach the menu bar before the bars take the mouse again.
            try? await Task.sleep(for: .milliseconds(80))
            passThrough(false)
        } else {
            var opened = false
            if !pressFirst.contains(target.app) {
                MenuExtras.sendClick(to: target, right: right)
                step("sent")
                opened = await Self.opens(before, app: app)
            }
            if !opened {
                let id = target.id
                step("pressing")
                _ = await Task.detached { MenuExtras.press([id]) }.value
                // An app that ignores the sent click but opens on a press skips the 300 ms wait from now on.
                if await Self.opens(before, app: app) { pressFirst.insert(target.app) } else { pressFirst.remove(target.app) }
            }
        }
        // shortcut: watches for 2 seconds after each press only for this line of the log; drop it once menus open fast.
        let shown = steps, id = target.id
        Task {
            for _ in 0..<200 {
                if !Self.overlays(app).subtracting(before).isEmpty {
                    return Log.write(.debug, "menu of \(id): \(shown.joined(separator: ", ")), open \(Int(Date().timeIntervalSince(start) * 1000)) ms after the click", source: "bar")
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            Log.write(.debug, "menu of \(id): \(shown.joined(separator: ", ")), no menu within 2 s", source: "bar")
        }
        if lengthSet {
            restore = Task { [weak self] in
                await Self.waitForClose(before, app: app)
                if !Task.isCancelled { self?.finish() }
            }
        }
        return true
    }

    private func align(_ start: MenuExtra, own: MenuExtra, anchorX: CGFloat) async -> MenuExtra {
        var target = start
        guard let window = target.window, abs(target.frame.minX - anchorX) >= 1 else { return target }
        var length = max(0, Self.length(ownWidth: own.frame.width, iconX: target.frame.minX, anchorX: anchorX))
        // The width of the icon is not quite the width of its window: measure once and correct once.
        for _ in 0..<2 {
            setWidth(length)
            guard let frame = await Self.moved(window, from: target.frame) else { break }
            target.frame = frame
            let error = frame.minX - anchorX
            if abs(error) < 1 || (length == 0 && error < 0) { break }
            length = max(0, length + error)
        }
        // The app learns the new place a moment after its window moves.
        for _ in 0..<10 where !MenuExtras.appSees(target, at: target.frame.minX) {
            try? await Task.sleep(for: .milliseconds(15))
        }
        return target
    }

    private func setWidth(_ points: CGFloat) {
        setLength(points)
        lengthSet = true
    }

    private func finish() {
        restore?.cancel()
        guard lengthSet else { return }
        setLength(nil)
        lengthSet = false
        settled = Date().addingTimeInterval(1.5)
    }

    /// Whether a menu or a popover opened within 300 ms.
    private static func opens(_ before: Set<UInt32>, app: pid_t?) async -> Bool {
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(25))
            if !overlays(app).subtracting(before).isEmpty { return true }
        }
        return false
    }

    /// The new frame of the window, once it moved; `nil` when it did not within 150 ms.
    private static func moved(_ window: UInt32, from old: CGRect) async -> CGRect? {
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(15))
            if let frame = WindowList.bounds(of: window), abs(frame.minX - old.minX) >= 0.5 { return frame }
        }
        return nil
    }

    /// The windows that a menu or a popover can be: those above the menu bar and those of the app, not the icons and not
    /// those of wm.
    private static func overlays(_ app: pid_t?) -> Set<UInt32> {
        let me = ProcessInfo.processInfo.processIdentifier
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(windows.compactMap { window in
            guard let id = window[kCGWindowNumber as String] as? UInt32, let owner = window[kCGWindowOwnerPID as String] as? pid_t,
                  owner != me, let layer = window[kCGWindowLayer as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  layer > Int(CGWindowLevelForKey(.statusWindow)) || owner == app, !(frame.minY <= 0 && frame.height < 40)
            else { return nil }
            return id
        })
    }

    /// Returns once the windows that the click opened are gone, or when none opened within a second.
    private static func waitForClose(_ before: Set<UInt32>, app: pid_t?) async {
        var opened: Set<UInt32> = []
        for _ in 0..<10 where opened.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
            opened = overlays(app).subtracting(before)
        }
        // At most 10 minutes.
        for _ in 0..<2400 where !opened.isEmpty && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            opened.formIntersection(overlays(app))
        }
    }
}
