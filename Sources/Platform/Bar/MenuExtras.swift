import AppKit
import ApplicationServices
import Core

/// An icon of the menu bar that an app or macOS shows (a "menu extra" or status item).
public struct MenuExtra: Sendable, Equatable {
    /// Stays the same while the app runs: `com.apple.menuextra.<name>` for an icon of macOS, else the bundle id of the app,
    /// with `#2` and so on for a second one.
    public var id: String
    /// The window that shows it, to take its picture.
    public var window: UInt32?
    public var app: String
    public var appName: String
    /// `wifi`, `clock` and the like for an icon of macOS, else what the app says about its icon.
    public var name: String
    /// In screen coordinates, origin at the top left.
    public var frame: CGRect
}

/// The menu extras of the menu bar of the main display. macOS has no API to move them into another window, so a bar shows a
/// picture of each one and presses the real one. They are found through Accessibility; the pictures need Screen Recording.
public enum MenuExtras {
    private static let system = "com.apple.menuextra."

    /// The place of each icon (by app, identifier and description) the last time macOS showed it. macOS hides the icons at
    /// the left when the menus of the front app need the room; one that was shown before stays in the list, at its old place.
    nonisolated(unsafe) private static var lastShown: [String: CGRect] = [:]
    /// The window of each icon, by the same key. A window keeps its id when the icon moves, but the place that an app gives
    /// can lag behind for a while after a move, and then matches the window of a neighbour.
    nonisolated(unsafe) private static var knownWindows: [String: UInt32] = [:]
    /// The app of each id, so that a click asks only that app: one app takes milliseconds, all of them up to a second.
    nonisolated(unsafe) private static var owners: [String: String] = [:]
    nonisolated(unsafe) private static var last: (extras: [MenuExtra], at: Date)?
    private static let lock = NSLock()

    private struct Item {
        var app: NSRunningApplication
        var element: AXUIElement
        var frame: CGRect
        var identifier: String
        var about: String
        /// macOS hides it now; `frame` is where it was.
        var hidden = false
        var key: String { "\(app.processIdentifier)/\(identifier)/\(about)" }
    }

    /// From left to right. It asks every app, so call it off the main thread.
    public static func list() -> [MenuExtra] { found().map(\.extra) }

    /// The last listing of all the apps when it is at most `age` seconds old, else a new one.
    public static func list(within age: TimeInterval) -> [MenuExtra] {
        if let last = lock.withLock({ last }), -last.at.timeIntervalSinceNow <= age { return last.extras }
        return list()
    }

    /// The icons of the apps that showed one of `ids` before, and wm's own; those of all the apps when none of `ids` was seen.
    public static func list(for ids: [String]) -> [MenuExtra] { found(apps: apps(of: ids)).map(\.extra) }

    /// Presses the first of `ids` that macOS shows, as a click on it does. `false` when there is none.
    public static func press(_ ids: [String]) -> Bool {
        let shown = found(apps: apps(of: ids))
        guard let element = ids.lazy.compactMap({ id in shown.first { $0.extra.id == id }?.element }).first else { return false }
        // The call can wait until the menu closes.
        AXUIElementSetMessagingTimeout(element, 0.5)
        AXUIElementPerformAction(element, kAXPressAction as CFString)
        return true
    }

    /// Whether the app of `extra` sees its icon at `x` yet. The window moves first; a menu opens at the place the app sees.
    public static func appSees(_ extra: MenuExtra, at x: CGFloat) -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: extra.app).first else { return true }
        // The place that Accessibility gives is 1 to 8 points from the edge of the window.
        return items(of: app).contains { abs($0.frame.minX - x) < 10 }
    }

    /// The id of wm's own icon.
    public static var ownID: String { Bundle.main.bundleIdentifier ?? "" }

    /// Clicks the icon in `frame` (screen, origin at the top left) where the pointer is, as the mouse does. `false`, and no
    /// click, when the pointer is not on it: wm never posts a click at another place, since that moves the pointer.
    public static func clickAtPointer(on frame: CGRect, right: Bool) -> Bool {
        guard let pointer = CGEvent(source: nil)?.location, frame.insetBy(dx: 2, dy: 2).contains(pointer) else { return false }
        for type: CGEventType in right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pointer, mouseButton: right ? .right : .left)
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: EventTap.ownEventTag)
            event?.post(tap: .cghidEventTap)
        }
        return true
    }

    /// A click on the icon sent to its app alone, which does not move the pointer. Some apps (Tauri, and those that read the
    /// current event) do nothing on `press` but take this.
    /// shortcut: macOS does not document that an app takes a click on its icon this way; `press` is the fallback.
    public static func sendClick(to extra: MenuExtra, right: Bool) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: extra.app).first else { return }
        let point = CGPoint(x: extra.frame.midX, y: extra.frame.midY)
        for type: CGEventType in right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: right ? .right : .left)
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: EventTap.ownEventTag)
            if let window = extra.window {
                event?.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window))
                event?.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window))
            }
            event?.postToPid(app.processIdentifier)
        }
    }

    /// A picture to show while there is none of the real icon: the icon of the app, or a symbol for an icon of macOS. It
    /// has the room around it that a menu extra has.
    @MainActor
    public static func placeholder(for extra: MenuExtra) -> (image: CGImage, size: CGSize)? {
        let size = CGSize(width: 32, height: 30), scale: CGFloat = 2
        let icon: NSImage?
        if extra.id.hasPrefix(system) {
            let symbols = [
                "wifi": "wifi", "battery": "battery.100percent", "clock": "clock", "controlcenter": "switch.2",
                "now-playing": "play.circle", "sound": "speaker.wave.2.fill", "focus-modes": "moon.fill", "bluetooth": "wave.3.right",
            ]
            let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
                .applying(.init(paletteColors: [NSColor(white: 0.85, alpha: 1)]))
            icon = NSImage(systemSymbolName: symbols[extra.name] ?? "circle.grid.2x2", accessibilityDescription: extra.name)?
                .withSymbolConfiguration(configuration)
        } else {
            icon = NSRunningApplication.runningApplications(withBundleIdentifier: extra.app).first?.icon
        }
        guard let icon, icon.size.width > 0, icon.size.height > 0,
              let context = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        let fit = min(16 / icon.size.width, 16 / icon.size.height)
        let drawn = CGSize(width: icon.size.width * fit, height: icon.size.height * fit)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { ($0, size) }
    }

    private static func apps(of ids: [String]) -> Set<String>? {
        let apps = lock.withLock { ids.compactMap { owners[$0] } }
        return apps.isEmpty ? nil : Set(apps + [ownID])
    }

    private static func name(of app: NSRunningApplication) -> String { app.bundleIdentifier ?? app.localizedName ?? "" }

    /// The icons of `apps`, or of all the apps; what it knows of the others stays.
    private static func found(apps: Set<String>? = nil) -> [(extra: MenuExtra, element: AXUIElement)] {
        let display = CGDisplayBounds(CGMainDisplayID())
        let running = NSWorkspace.shared.runningApplications.filter { apps?.contains(name(of: $0)) ?? true }
        let asked = Set(running.map(\.processIdentifier))
        let unasked = { (key: String) in apps != nil && !asked.contains(pid_t(key.prefix { $0 != "/" }) ?? 0) }
        // Outside the lock: a click does not wait while the pictures ask all the apps.
        let all = running.flatMap { Self.items(of: $0) }
        // An icon that macOS does not show has a place outside the menu bar: one that it hid for room keeps its old place,
        // and one that was never shown (a module of Control Center that is off) is left out.
        let items: [Item] = lock.withLock {
            var kept: [Item] = []
            var alive = lastShown.filter { key, _ in unasked(key) }
            for var item in all {
                let key = item.key
                let shown = abs(item.frame.minY - display.minY) < 20 && item.frame.midX > display.minX && item.frame.midX < display.maxX
                if shown {
                    alive[key] = item.frame
                } else if let old = lastShown[key] {
                    item.frame = old
                    item.hidden = true
                    alive[key] = old
                } else {
                    continue
                }
                kept.append(item)
            }
            lastShown = alive
            return kept.sorted { $0.frame.minX < $1.frame.minX }
        }
        // shortcut: the layer of these windows is not documented, and macOS 26 gives all of them to Control Center; look
        // here first when a new macOS shows no pictures.
        let windows: [(id: UInt32, frame: CGRect)] = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [])
            .compactMap { window in
                guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
                      let id = window[kCGWindowNumber as String] as? UInt32,
                      let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                      let frame = CGRect(dictionaryRepresentation: bounds), frame.minY == display.minY, frame.height < 60
                else { return nil }
                return (id, frame)
            }
        let matched = lock.withLock { windowsOf(items, windows, unasked: unasked) }
        var seen: [String: Int] = [:]
        let result = items.map { item -> (extra: MenuExtra, element: AXUIElement) in
            let window = matched[item.key]
            let isSystem = item.identifier.hasPrefix(system)
            let app = name(of: item.app)
            let base = isSystem ? item.identifier : app
            let count = seen[base, default: 0] + 1
            seen[base] = count
            let extra = MenuExtra(
                id: count == 1 ? base : "\(base)#\(count)", window: window?.id, app: app, appName: item.app.localizedName ?? "",
                name: isSystem ? String(item.identifier.dropFirst(system.count)) : item.identifier.isEmpty ? item.about : item.identifier,
                frame: window?.frame ?? item.frame)
            return (extra, item.element)
        }
        lock.withLock {
            if apps == nil {
                owners = [:]
                last = (result.map(\.extra), Date())
            }
            for (extra, _) in result { owners[extra.id] = extra.app }
        }
        return result
    }

    /// The window of each shown icon: the one it had while it is still there, else the nearest to the place that
    /// Accessibility gives (1 to 8 points from the edge of the window). A match is kept only when no other icon is as near.
    /// The windows of the icons of apps not asked now stay theirs.
    private static func windowsOf(
        _ items: [Item], _ windows: [(id: UInt32, frame: CGRect)], unasked: (String) -> Bool
    ) -> [String: (id: UInt32, frame: CGRect)] {
        let shown = items.filter { !$0.hidden }
        var result: [String: (id: UInt32, frame: CGRect)] = [:]
        var free = windows.filter { window in !knownWindows.contains { key, id in id == window.id && unasked(key) } }
        for item in shown {
            guard let id = knownWindows[item.key], let index = free.firstIndex(where: { $0.id == id }) else { continue }
            result[item.key] = free.remove(at: index)
        }
        for item in shown where result[item.key] == nil {
            let distance = { (window: (id: UInt32, frame: CGRect)) in abs(window.frame.minX - item.frame.minX) }
            guard let index = free.indices.filter({ distance(free[$0]) < 12 }).min(by: { distance(free[$0]) < distance(free[$1]) })
            else { continue }
            let window = free[index]
            let nearer = shown.contains { $0.key != item.key && result[$0.key] == nil && abs(window.frame.minX - $0.frame.minX) <= distance(window) }
            if !nearer { knownWindows[item.key] = window.id }
            result[item.key] = free.remove(at: index)
        }
        knownWindows = knownWindows.filter { key, id in
            unasked(key) || windows.contains { $0.id == id } || items.contains { $0.key == key && $0.hidden }
        }
        return result
    }

    private static func items(of app: NSRunningApplication) -> [Item] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
              let children: [AXUIElement] = attribute(bar, kAXChildrenAttribute)
        else { return [] }
        return children.compactMap { child in
            guard let position: AXValue = attribute(child, kAXPositionAttribute), let extent: AXValue = attribute(child, kAXSizeAttribute)
            else { return nil }
            var frame = CGRect.zero
            guard AXValueGetValue(position, .cgPoint, &frame.origin), AXValueGetValue(extent, .cgSize, &frame.size) else { return nil }
            return Item(
                app: app, element: child, frame: frame, identifier: attribute(child, "AXIdentifier") ?? "",
                about: attribute(child, kAXDescriptionAttribute) ?? "")
        }
    }

    private static func attribute<Value>(_ element: AXUIElement, _ name: String) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}
