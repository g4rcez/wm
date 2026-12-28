import AppKit
import Core

/// Runs `body`, which opens a menu and so holds the main thread until the menu closes, from the run loop and not from the main queue.
/// A block of the main queue (a `Task` of the main actor too) that waits stops that queue: the watchdog of the event taps gets no answer
/// then and switches the taps off, so no bind works in the menu.
@MainActor
public func runOutsideMainQueue(_ body: @escaping @MainActor () -> Void) {
    RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated(body) }
}

/// Shows a menu tree as an `NSMenu` at the pointer. Choosing an item calls `onChoose` with its token.
@MainActor
public final class MenuPopup: NSObject {
    private var onChoose: ((Int) -> Void)?

    public override init() { super.init() }

    /// Blocks while the menu is open, like every `NSMenu` pop-up: call it in `runOutsideMainQueue`.
    public func show(_ root: MenuNode, at point: NSPoint = NSEvent.mouseLocation, onChoose: @escaping (Int) -> Void) {
        self.onChoose = onChoose
        let menu = build(root.children, title: "")
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    private func build(_ nodes: [MenuNode], title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for node in nodes {
            if node.title.isEmpty {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: node.title, action: node.children.isEmpty ? #selector(chosen(_:)) : nil, keyEquivalent: "")
            item.target = self
            item.isEnabled = node.enabled
            if let token = node.token { item.representedObject = token }
            if let shortcut = node.shortcut { item.attributedTitle = Self.title(node.title, shortcut) }
            if !node.children.isEmpty { item.submenu = build(node.children, title: node.title) }
            menu.addItem(item)
        }
        return menu
    }

    /// The title with the shortcut at the end, in a lighter colour (an item cannot show a key equivalent that wm does not own).
    private static func title(_ title: String, _ shortcut: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: title)
        text.append(NSAttributedString(string: "   " + shortcut, attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
        return text
    }

    @objc private func chosen(_ item: NSMenuItem) {
        if let token = item.representedObject as? Int { onChoose?(token) }
    }
}
