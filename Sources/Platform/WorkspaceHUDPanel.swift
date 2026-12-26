import AppKit
import Core

/// What the user picked from the menu of an icon of the card.
public enum HUDAction: Sendable, Equatable {
    case float
    case tile
    /// Windows of the app always open on this workspace.
    case alwaysOpen(workspace: String)
}

/// The card that shows the workspace that you switched to, with the apps that are on it (their icons, or a small picture of
/// the layout with an icon in each window). It does not take the focus. It stays while the pointer is over it, and a right
/// click on an icon opens a menu to make a rule for that app.
@MainActor
public final class WorkspaceHUDPanel: NSObject {
    private let panel = HUDPanelWindow()
    private let effect = NSVisualEffectView()
    private let body = HUDBodyView()
    private var hideTimer: Timer?
    private var hovering = false
    private var menuOpen = false
    private var seconds = 1.2
    private var animation = 0.12
    private var icons: [String: NSImage] = [:]

    /// The user chose an action for an app of the card.
    public var onAction: ((_ icon: HUDIcon, _ action: HUDAction) -> Void)?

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
        effect.addSubview(body)
        panel.contentView = effect
        body.onHover = { [weak self] inside in
            guard let self else { return }
            hovering = inside
            if !inside { scheduleHide() }
        }
        body.onMenu = { [weak self] icon, view, event in self?.openMenu(icon, from: view, event: event) }
    }

    /// Shows `content` on the monitor whose usable area is `workArea` (Accessibility coordinates: origin top-left, y down).
    /// Calling it again replaces the content and starts the time again.
    public func show(_ content: HUDContent, settings: HUDSettings, style: ResolvedStyle, on workArea: CGRect) {
        let theme = Theme(style)
        theme.configure(effect)
        panel.hasShadow = style.shadow
        seconds = settings.duration
        animation = style.animation
        for icon in content.icons where icons[icon.bundleID] == nil { icons[icon.bundleID] = Self.image(for: icon.bundleID) }
        let size = body.configure(content: content, style: settings.style, theme: theme, icons: icons)
        body.frame = CGRect(origin: .zero, size: size)
        effect.maskImage = Theme.roundedMask(radius: min(size.height / 2, theme.size(22)))
        let margin: CGFloat = 20
        let y = settings.position == .top ? workArea.minY + margin : workArea.maxY - margin - size.height
        let rect = CGRect(x: workArea.midX - size.width / 2, y: y, width: size.width, height: size.height)
        let wasShown = panel.isVisible
        panel.setFrame(Displays.cocoaRect(rect), display: true)
        if !wasShown { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        LayerSpaces.lift(panel)
        panel.invalidateShadow()
        fade(to: 1)
        scheduleHide()
    }

    public func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        hovering = false
        guard panel.isVisible else { return }
        fade(to: 0) { [panel] in panel.orderOut(nil) }
    }

    private func fade(to alpha: CGFloat, then done: (@MainActor () -> Void)? = nil) {
        guard animation > 0 else {
            panel.alphaValue = alpha
            done?()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = animation
            panel.animator().alphaValue = alpha
        }, completionHandler: {
            MainActor.assumeIsolated {
                // A card that came back during the fade stays.
                if alpha == 0, self.panel.alphaValue > 0.01 { return }
                done?()
            }
        })
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The pointer on the card, or its menu open: wait for them to go.
                if self.hovering || self.menuOpen { return }
                self.hide()
            }
        }
    }

    private func openMenu(_ icon: HUDIcon, from view: NSView, event: NSEvent) {
        let menu = NSMenu()
        let workspace = body.workspace
        let toggle = NSMenuItem(title: icon.floating ? "Tile \(icon.name)" : "Float \(icon.name)", action: #selector(chose(_:)), keyEquivalent: "")
        toggle.target = self
        toggle.representedObject = Choice(icon: icon, action: icon.floating ? .tile : .float)
        menu.addItem(toggle)
        let always = NSMenuItem(title: "Always open on workspace \(workspace)", action: #selector(chose(_:)), keyEquivalent: "")
        always.target = self
        always.representedObject = Choice(icon: icon, action: .alwaysOpen(workspace: workspace))
        menu.addItem(always)
        menuOpen = true
        NSMenu.popUpContextMenu(menu, with: event, for: view)
        menuOpen = false
        scheduleHide()
    }

    private final class Choice: NSObject {
        let icon: HUDIcon
        let action: HUDAction
        init(icon: HUDIcon, action: HUDAction) {
            self.icon = icon
            self.action = action
        }
    }

    @objc private func chose(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? Choice else { return }
        onAction?(choice.icon, choice.action)
    }

    /// The icon of an app, or the generic one when the app is not installed (a bundle id of another Mac).
    private static func image(for bundleID: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

/// A window that never takes the focus, but gets the clicks.
private final class HUDPanelWindow: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The inside of the card: the name of the workspace, then the icons or the picture of the layout.
private final class HUDBodyView: NSView {
    var onHover: ((Bool) -> Void)?
    var onMenu: ((HUDIcon, NSView, NSEvent) -> Void)?
    private(set) var workspace = ""
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { false }

    /// Fills the card and gives its size.
    func configure(content: HUDContent, style: HUDSettings.Style, theme: Theme, icons: [String: NSImage]) -> CGSize {
        subviews.forEach { $0.removeFromSuperview() }
        workspace = content.workspace
        let pad = theme.size(14)
        let gap = theme.size(10)
        let iconSize = theme.size(32)

        let label = NSTextField(labelWithString: content.workspace)
        label.font = theme.font(18, .semibold)
        label.textColor = theme.inkColor()
        label.sizeToFit()

        var x = pad
        var height = iconSize + pad * 2
        label.setFrameOrigin(CGPoint(x: x, y: (height - label.frame.height) / 2))
        addSubview(label)
        x += label.frame.width + gap

        if content.icons.isEmpty {
            let empty = NSTextField(labelWithString: "empty")
            empty.font = theme.font(13)
            empty.textColor = theme.inkColor(0.55)
            empty.sizeToFit()
            empty.setFrameOrigin(CGPoint(x: x, y: (height - empty.frame.height) / 2))
            addSubview(empty)
            x += empty.frame.width
        } else if style == .icons {
            for icon in content.icons {
                let view = HUDIconView(icon: icon, image: icons[icon.bundleID], onMenu: { [weak self] icon, view, event in self?.onMenu?(icon, view, event) })
                view.frame = CGRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
                addSubview(view)
                x += iconSize + gap
            }
            x -= gap
        } else {
            // A picture of the monitor with each window as a rectangle and the icon of its app in it.
            height = iconSize * 1.9 + pad * 2
            label.setFrameOrigin(CGPoint(x: pad, y: (height - label.frame.height) / 2))
            let picture = CGSize(width: iconSize * 1.9 * max(content.aspect, 0.5), height: iconSize * 1.9)
            let frame = CGRect(x: x, y: pad, width: picture.width, height: picture.height)
            let map = HUDMapView(content: content, icons: icons, theme: theme, onMenu: { [weak self] icon, view, event in self?.onMenu?(icon, view, event) })
            map.frame = frame
            addSubview(map)
            x += picture.width
        }
        return CGSize(width: x + pad, height: height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

private final class HUDIconView: NSImageView {
    let icon: HUDIcon
    private let onMenu: (HUDIcon, NSView, NSEvent) -> Void

    init(icon: HUDIcon, image: NSImage?, onMenu: @escaping (HUDIcon, NSView, NSEvent) -> Void) {
        self.icon = icon
        self.onMenu = onMenu
        super.init(frame: .zero)
        self.image = image
        imageScaling = .scaleProportionallyUpOrDown
        toolTip = icon.name
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func rightMouseDown(with event: NSEvent) { onMenu(icon, self, event) }
}

/// The windows of the workspace as rectangles on the shape of the monitor, with the icon of the app in the middle.
private final class HUDMapView: NSView {
    private let tiles: [(icon: HUDIcon, image: NSImage?)]
    private let content: HUDContent
    private let theme: Theme
    private let onMenu: (HUDIcon, NSView, NSEvent) -> Void

    init(content: HUDContent, icons: [String: NSImage], theme: Theme, onMenu: @escaping (HUDIcon, NSView, NSEvent) -> Void) {
        self.content = content
        self.theme = theme
        self.onMenu = onMenu
        tiles = content.tiles.map { ($0.icon, icons[$0.icon.bundleID]) }
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var rects: [CGRect] { content.rects(in: bounds.size).map { $0.insetBy(dx: 1.5, dy: 1.5) } }

    override func draw(_ dirtyRect: NSRect) {
        theme.inkColor(0.08).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        for (index, rect) in rects.enumerated() where rect.width > 2 && rect.height > 2 {
            theme.inkColor(0.16).setFill()
            let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
            path.fill()
            theme.inkColor(0.35).setStroke()
            path.lineWidth = 1
            path.stroke()
            let side = min(rect.width, rect.height, 26) * 0.8
            if let image = tiles[index].image, side >= 8 {
                image.draw(in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = rects.lastIndex(where: { $0.contains(point) }) else { return }
        onMenu(tiles[index].icon, self, event)
    }
}
