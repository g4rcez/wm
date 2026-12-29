import ApplicationServices
import Foundation

/// Reads the selected text and the file of the app in front, through the Accessibility API. It has its own thread, so an app that
/// does not answer cannot stall wm.
public final class FrontDocument: Sendable {
    private let thread = AXThread(name: "wm-document")

    public init() {}

    /// The selected text, or `nil` when the app does not give it.
    public func selection(pid: pid_t) async -> String? {
        await thread.run { Self.value(pid, kAXFocusedUIElementAttribute, kAXSelectedTextAttribute) }
    }

    /// The path of the file of the focused window.
    public func path(pid: pid_t) async -> String? {
        let address = await thread.run { Self.value(pid, kAXFocusedWindowAttribute, kAXDocumentAttribute) }
        guard let address, let url = URL(string: address), url.isFileURL else { return address?.hasPrefix("/") == true ? address : nil }
        return url.path
    }

    private static func value(_ pid: pid_t, _ element: String, _ name: String) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var focused: CFTypeRef?, value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, element as CFString, &focused) == .success, let focused,
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let target = unsafeDowncast(focused, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(target, 1)
        guard AXUIElementCopyAttributeValue(target, name as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
