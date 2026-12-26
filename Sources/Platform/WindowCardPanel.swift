import AppKit
import Core

/// The card of `window card`: the icon and the name of the app of a window, and the keys that act on that window, as buttons
/// too. It never takes the focus. The window under it is dimmed by its owner.
@MainActor
public final class WindowCardPanel: NSObject {
    private let panel = CardPanelWindow()
    private let effect = NSVisualEffectView()
    private var actions: [CardAction] = []

    /// A button was clicked.
    public var onAction: ((CardAction) -> Void)?

    public var isShown: Bool { panel.isVisible }

    public override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .transient]
        panel.contentView = effect
    }

    /// Shows the card in the middle of `window` (Accessibility coordinates: origin top-left, y down), kept on the screen
    /// `area`.
    public func show(appName: String, icon: NSImage?, over window: CGRect, within area: CGRect, style: ResolvedStyle) {
        let theme = Theme(style)
        theme.configure(effect)
        panel.hasShadow = style.shadow
        actions = []
        effect.subviews.forEach { $0.removeFromSuperview() }

        let header = NSStackView()
        header.orientation = .horizontal
        header.spacing = theme.size(10)
        if let icon {
            let view = NSImageView(image: icon)
            view.imageScaling = .scaleProportionallyUpOrDown
            view.widthAnchor.constraint(equalToConstant: theme.size(36)).isActive = true
            view.heightAnchor.constraint(equalToConstant: theme.size(36)).isActive = true
            header.addArrangedSubview(view)
        }
        let name = NSTextField(labelWithString: appName)
        name.font = theme.font(17, .semibold)
        name.textColor = theme.inkColor()
        header.addArrangedSubview(name)

        let workspaces = row(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "+"].map { key in
            (key, CardKeys.action(forKey: key == "+" ? "equal" : key))
        }, theme: theme)
        let toggles = row([("Float  f", .float), ("Sticky  s", .sticky), ("Full  m", .fullscreen), ("PiP  p", .pip)], theme: theme)
        let hint = NSTextField(labelWithString: "← ↑ ↓ → swap    esc close")
        hint.font = theme.font(11)
        hint.textColor = theme.inkColor(0.55)

        let stack = NSStackView(views: [header, workspaces, toggles, hint])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = theme.size(10)
        // The padding is made here, not with `edgeInsets`: a stack that has a row wider than the rest does not keep the side insets.
        let padding = CGSize(width: 36, height: 30)
        let inner = stack.fittingSize
        stack.frame = CGRect(x: padding.width / 2, y: padding.height / 2, width: inner.width, height: inner.height)
        effect.addSubview(stack)
        effect.maskImage = Theme.roundedMask(radius: theme.size(16))

        let size = CGSize(width: inner.width + padding.width, height: inner.height + padding.height)
        var rect = CGRect(x: window.midX - size.width / 2, y: window.midY - size.height / 2, width: size.width, height: size.height)
        rect.origin.x = min(max(rect.minX, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8))
        rect.origin.y = min(max(rect.minY, area.minY + 8), max(area.minY + 8, area.maxY - size.height - 8))
        panel.setFrame(Displays.cocoaRect(rect), display: true)
        panel.orderFrontRegardless()
        LayerSpaces.lift(panel)
        panel.invalidateShadow()
    }

    public func hide() { panel.orderOut(nil) }

    /// Whether `point` (Accessibility coordinates) is on the card.
    public func contains(_ point: CGPoint) -> Bool {
        panel.isVisible && panel.frame.contains(Displays.cocoaRect(CGRect(origin: point, size: .zero)).origin)
    }

    private func row(_ items: [(String, CardAction)], theme: Theme) -> NSStackView {
        let buttons = items.map { title, action -> NSButton in
            actions.append(action)
            let button = NSButton(title: title, target: self, action: #selector(clicked(_:)))
            button.tag = actions.count - 1
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = theme.font(12, .medium)
            return button
        }
        let stack = NSStackView(views: buttons)
        stack.orientation = .horizontal
        stack.spacing = theme.size(4)
        return stack
    }

    @objc private func clicked(_ sender: NSButton) {
        guard actions.indices.contains(sender.tag) else { return }
        onAction?(actions[sender.tag])
    }
}

private final class CardPanelWindow: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
