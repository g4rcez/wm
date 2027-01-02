import AppKit
import ApplicationServices

/// Before macOS 27 the Dock does not see a desktop that another process makes: Mission Control does not list it and no swipe goes
/// there. So wm presses the + button of Mission Control, which shows for a moment.
@MainActor
enum MissionControl {
    private typealias SendNotification = @convention(c) (CFString, Int32) -> Int32
    private static let sendNotification: SendNotification? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification")
        .map { unsafeBitCast($0, to: SendNotification.self) }

    static var canAddDesktops: Bool { sendNotification != nil && AXIsProcessTrusted() }

    /// Adds `count` desktops at the end of the display. `false` when macOS did not add them all.
    static func addDesktops(_ count: Int, on display: CGDirectDisplayID) -> Bool {
        guard canAddDesktops, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        let wasOpen = root(of: app) != nil
        if !wasOpen { toggle() }
        defer {
            // A swipe that comes while Mission Control closes is lost.
            if !wasOpen, root(of: app) != nil {
                toggle()
                _ = wait { root(of: app) == nil }
            }
        }
        guard let area = wait({ root(of: app).flatMap { spaces(in: $0, of: display) } }),
              let list = wait({ find("mc.spaces.list", in: area) }), let add = wait({ find("mc.spaces.add", in: area) }) else { return false }
        for _ in 0..<count {
            let before = children(of: list).count
            guard AXUIElementPerformAction(add, kAXPressAction as CFString) == .success, wait({ children(of: list).count > before }) else { return false }
        }
        return true
    }

    private static func toggle() { _ = sendNotification?("com.apple.expose.awake" as CFString, 0) }

    private static func root(of dock: AXUIElement) -> AXUIElement? { children(of: dock).first { attribute($0, "AXIdentifier") == "mc" } }

    private static func spaces(in root: AXUIElement, of display: CGDirectDisplayID) -> AXUIElement? {
        let displays = children(of: root).filter { attribute($0, "AXIdentifier") == "mc.display" }
        return displays.first { attribute($0, "AXDisplayID") == Int(display) } ?? (displays.count == 1 ? displays[0] : nil)
    }

    private static func find(_ identifier: String, in element: AXUIElement, depth: Int = 3) -> AXUIElement? {
        if attribute(element, "AXIdentifier") == identifier { return element }
        guard depth > 0 else { return nil }
        for child in children(of: element) {
            if let found = find(identifier, in: child, depth: depth - 1) { return found }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] { attribute(element, kAXChildrenAttribute) ?? [] }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func wait<T>(_ value: () -> T?) -> T? {
        for _ in 0..<100 {
            if let found = value() { return found }
            usleep(20_000)
        }
        return nil
    }

    private static func wait(_ condition: () -> Bool) -> Bool { wait { condition() ? true : nil } ?? false }
}
