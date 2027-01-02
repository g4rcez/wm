import AppKit
import ApplicationServices
import Core
import PrivateApi

/// Watches one application through the Accessibility API. Every AX call runs on the watcher's own thread, except the frame writes,
/// which have a queue per window (`FrameWriter`).
public final class AppWatcher: @unchecked Sendable {
    public let pid: pid_t
    private let thread: AXThread
    private let onChange: @Sendable (pid_t) -> Void
    private let bundleID: String
    private let appName: String

    // Confined to `thread` from here on.
    private var app: AXUIElement?
    private var observer: AXObserver?
    private var elements: [WindowID: AXUIElement] = [:]
    private var observed: Set<WindowID> = []
    /// The windows that were seen with a title-bar button (see `hasTitleButtons`).
    private var titled: Set<WindowID> = []
    private var interface: EnhancedInterface?
    /// Whether a title change of a window is reported (see `watchTitles`).
    private var titleWatching = false

    // Used by the caller's thread and the watcher thread, under `writersLock`.
    private let writersLock = NSLock()
    private var writers: [WindowID: FrameWriter] = [:]

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
    ]

    public var bundleIdentifier: String { bundleID }
    public var name: String { appName }

    public init(application: NSRunningApplication, onChange: @escaping @Sendable (pid_t) -> Void) {
        pid = application.processIdentifier
        bundleID = application.bundleIdentifier ?? ""
        appName = application.localizedName ?? ""
        self.onChange = onChange
        thread = AXThread(name: "ax-\(application.processIdentifier)")
        thread.async { [self] in setUp() }
    }

    private func setUp() {
        let element = AXUIElementCreateApplication(pid)
        // A hung app must fail fast instead of blocking its thread for the default 6 seconds.
        AXUIElementSetMessagingTimeout(element, 1)
        app = element
        interface = EnhancedInterface(app: element)

        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            let watcher = Unmanaged<AppWatcher>.fromOpaque(context).takeUnretainedValue()
            watcher.onChange(watcher.pid)
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
        observer = created
        CFRunLoopAddSource(thread.runLoop, AXObserverGetRunLoopSource(created), .defaultMode)
        register(ObserverRegistration(Self.appNotifications), late: false)
    }

    /// `late`: the app did not answer before. It may have opened windows since then, so they are read when it does.
    private func register(_ registration: ObserverRegistration, late: Bool) {
        guard let observer, let app else { return }
        var registration = registration
        let context = Unmanaged.passUnretained(self).toOpaque()
        let before = registration.missing.count
        let wait = registration.attempt { AXObserverAddNotification(observer, app, $0 as CFString, context) }
        if late, registration.missing.count < before { onChange(pid) }
        guard let wait else { return }
        let next = registration
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            thread.async { self.register(next, late: true) }
        }
    }

    /// Reports a change of the title of any window of the app, as it happens, and not at the next refresh. A browser changes its title
    /// all the time and every report reads all windows again, so it is on only for the apps that a dynamic rule needs.
    public func watchTitles(_ enabled: Bool) {
        thread.async { [self] in
            guard enabled != titleWatching else { return }
            titleWatching = enabled
            guard let observer else { return }
            let context = Unmanaged.passUnretained(self).toOpaque()
            for id in observed {
                guard let window = elements[id] else { continue }
                if enabled {
                    AXObserverAddNotification(observer, window, kAXTitleChangedNotification as CFString, context)
                } else {
                    AXObserverRemoveNotification(observer, window, kAXTitleChangedNotification as CFString)
                }
            }
        }
    }

    public func stop() {
        thread.async { [self] in
            if let observer {
                CFRunLoopRemoveSource(thread.runLoop, AXObserverGetRunLoopSource(observer), .defaultMode)
            }
            observer = nil
            app = nil
            elements = [:]
            writersLock.withLock { writers = [:] }
            thread.stop()
        }
    }

    /// All windows of the app with their current attributes. `nil` when the app cannot be read now (busy, just woken):
    /// that says nothing about its windows.
    /// The list of the app holds only the windows of the desktops that show. `elsewhere` are windows on other desktops to find.
    public func snapshot(elsewhere: Set<WindowID> = []) async -> [WindowInfo]? {
        // An app that quits stops the thread: then nothing can be read, the same as a busy app.
        await thread.run(orElse: nil) { [self] in readWindows(elsewhere: elsewhere) }
    }

    /// Only the frames of the windows: 2 AX reads per window instead of the 8 of `snapshot`. It leaves the watcher's
    /// window bookkeeping alone, so it cannot replace `snapshot` for the refresh.
    public func frames() async -> [WindowID: CGRect] {
        await thread.run(orElse: [:]) { [self] in
            finishWrites()
            guard let app, let list: [AXUIElement] = attribute(app, kAXWindowsAttribute) else { return [:] }
            var result: [WindowID: CGRect] = [:]
            for window in list {
                guard let id = windowID(window) else { continue }
                result[id] = CGRect(
                    origin: point(window, kAXPositionAttribute) ?? .zero, size: size(window, kAXSizeAttribute) ?? .zero
                )
            }
            return result
        }
    }

    public func focusedWindow() async -> WindowID? {
        await thread.run(orElse: nil) { [self] in
            guard let app, let window: AXUIElement = attribute(app, kAXFocusedWindowAttribute) else { return nil }
            return windowID(window)
        }
    }

    /// Moves and resizes a window. `completion` runs on a background queue when the AX calls are done, with the
    /// time they took in seconds (0 for a window that is not known). With `glideFrom`, the frame the window has now, the app
    /// draws the move itself.
    public func setFrame(
        _ id: WindowID, _ frame: CGRect, glideFrom: CGRect? = nil, completion: @escaping @Sendable (Double) -> Void
    ) {
        guard let writer = writer(id) else { return thread.async { completion(0) } }
        writer.write(frame, glideFrom: glideFrom, completion: completion)
    }

    /// For the end of wm: an app that wm left without its "enhanced user interface" gets it back.
    public func restoreInterface() {
        writersLock.withLock { writers.values.first }?.restoreInterface()
    }

    /// Forgets the size that `setFrame` set last, so the next call writes size, position and size again. For a window whose real
    /// size changed behind wm's back.
    public func forgetSize(_ id: WindowID) {
        writer(id)?.forgetSize()
    }

    private func writer(_ id: WindowID) -> FrameWriter? { writersLock.withLock { writers[id] } }

    /// A read sees every frame that was sent before it, as if the writes ran on the watcher thread.
    private func finishWrites() {
        for writer in writersLock.withLock({ Array(writers.values) }) { writer.finish() }
    }

    /// `hidden`: macOS has the window out of sight (`LayerSpaces`).
    public func raise(_ id: WindowID, hidden: Bool = false) {
        thread.async { [self] in
            guard let app, let window = elements[id] else { return }
            if hidden { wm_bring_to_front(pid, id) }
            AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
    }

    /// The Accessibility role of what the app has at `point`.
    public func role(at point: CGPoint) async -> String? {
        await thread.run(orElse: nil) { [self] in
            var hit: AXUIElement?
            guard let app, AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, let hit else { return nil }
            return attribute(hit, kAXRoleAttribute)
        }
    }

    /// Brings a window on screen without the focus: it lands behind the windows of the app in front. `completion` runs on a background queue.
    public func raiseBehind(_ id: WindowID, completion: @escaping @Sendable () -> Void = {}) {
        thread.async { [self] in
            if let window = elements[id] { AXUIElementPerformAction(window, kAXRaiseAction as CFString) }
            completion()
        }
    }

    /// Enters or leaves macOS fullscreen (the window gets a Space of its own).
    public func setFullscreen(_ id: WindowID, _ on: Bool) {
        thread.async { [self] in
            guard let window = elements[id] else { return }
            AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        }
    }

    public func close(_ id: WindowID) {
        thread.async { [self] in
            guard let window = elements[id],
                  let button: AXUIElement = attribute(window, kAXCloseButtonAttribute) else { return }
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    public func minimize(_ id: WindowID) {
        thread.async { [self] in
            guard let window = elements[id] else { return }
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
    }

    // MARK: - AX helpers (watcher thread only)

    private func find(_ wanted: Set<WindowID>) -> [AXUIElement] {
        var left = wanted
        var found: [AXUIElement] = []
        let end = ProcessInfo.processInfo.systemUptime + Self.findSeconds
        for id in UInt64(0)..<Self.findIDs where !left.isEmpty {
            guard ProcessInfo.processInfo.systemUptime < end else { break }
            var token = Data()
            withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: UInt32(0)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: UInt32(0x636F_636F)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: id) { token.append(contentsOf: $0) }
            guard let element = _AXUIElementCreateWithRemoteToken(token as CFData) else { continue }
            AXUIElementSetMessagingTimeout(element, 1)
            var role: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            if result == .cannotComplete { break }
            guard result == .success, role as? String == kAXWindowRole, let window = windowID(element), left.remove(window) != nil else { continue }
            found.append(element)
        }
        return found
    }

    /// An app gives its elements ids from 0 up, and its windows come early.
    private static let findIDs: UInt64 = 5000
    private static let findSeconds: TimeInterval = 0.3

    private func readWindows(elsewhere: Set<WindowID>) -> [WindowInfo]? {
        finishWrites()
        guard let app, let list: [AXUIElement] = attribute(app, kAXWindowsAttribute) else { return nil }
        var infos: [WindowInfo] = []
        var alive: Set<WindowID> = []
        let missing = elsewhere.subtracting(elements.keys).subtracting(list.compactMap(windowID))
        let found = missing.isEmpty ? [] : find(missing)
        for (index, window) in (list + found).enumerated() {
            guard let id = windowID(window) else { continue }
            alive.insert(id)
            elements[id] = window
            addWriter(id, window)
            // A found window is watched when the app lists it.
            if index < list.count { subscribe(window, id) }
            let position: CGPoint = point(window, kAXPositionAttribute) ?? .zero
            let size: CGSize = size(window, kAXSizeAttribute) ?? .zero
            let subrole: String = attribute(window, kAXSubroleAttribute) ?? ""
            var info = WindowInfo(
                id: id,
                pid: pid,
                bundleID: bundleID,
                appName: appName,
                title: attribute(window, kAXTitleAttribute) ?? "",
                role: attribute(window, kAXRoleAttribute) ?? "",
                subrole: subrole,
                identifier: attribute(window, "AXIdentifier") ?? "",
                frame: CGRect(origin: position, size: size),
                isMinimized: attribute(window, kAXMinimizedAttribute) ?? false,
                isFullscreen: attribute(window, "AXFullScreen") ?? false
            )
            if subrole == "AXStandardWindow" {
                info.hasTitleButtons = hasTitleButtons(window, id)
                if !info.hasTitleButtons {
                    info.isResizable = isSettable(window, kAXSizeAttribute)
                    info.holdsOnlyMenu = holdsOnlyMenu(window)
                }
            }
            infos.append(info)
        }
        // A window on another desktop is not listed, and its element still works.
        for id in elements.keys where !alive.contains(id) && WindowSpace.place(of: id) == .elsewhere { alive.insert(id) }
        elements = elements.filter { alive.contains($0.key) }
        observed.formIntersection(alive)
        titled.formIntersection(alive)
        writersLock.withLock { writers = writers.filter { alive.contains($0.key) } }
        return infos
    }

    private func addWriter(_ id: WindowID, _ window: AXUIElement) {
        guard let interface else { return }
        if let old = writer(id), CFEqual(old.window, window) { return }
        let new = FrameWriter(window: window, id: id, interface: interface)
        writersLock.withLock { writers[id] = new }
    }

    private func subscribe(_ window: AXUIElement, _ id: WindowID) {
        guard let observer, !observed.contains(id) else { return }
        observed.insert(id)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.windowNotifications {
            AXObserverAddNotification(observer, window, name as CFString, context)
        }
        if titleWatching { AXObserverAddNotification(observer, window, kAXTitleChangedNotification as CFString, context) }
    }

    /// Whether the window has a title-bar button. A window that has one keeps it, so only that answer is remembered: a window
    /// that gets its buttons late is not left out for good.
    private func hasTitleButtons(_ window: AXUIElement, _ id: WindowID) -> Bool {
        if titled.contains(id) { return true }
        let names = [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute, "AXFullScreenButton"]
        let found = names.contains { (attribute(window, $0) as AXUIElement?) != nil }
        if found { titled.insert(id) }
        return found
    }

    /// A window whose children are all menus is a popup that an app draws itself (a context menu).
    private func holdsOnlyMenu(_ window: AXUIElement) -> Bool {
        guard let children: [AXUIElement] = attribute(window, kAXChildrenAttribute), !children.isEmpty else { return false }
        return children.allSatisfy { (attribute($0, kAXRoleAttribute) as String?) == kAXMenuRole }
    }

    private func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success && settable.boolValue
    }

    private func windowID(_ window: AXUIElement) -> WindowID? {
        var id: UInt32 = 0
        return _AXUIElementGetWindow(window, &id) == .success && id != 0 ? id : nil
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private func point(_ element: AXUIElement, _ name: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &result) ? result : nil
    }

    private func size(_ element: AXUIElement, _ name: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &result) ? result : nil
    }
}
