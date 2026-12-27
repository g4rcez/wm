import AppKit
import Core

/// The live picture of a private window at the place of the window. macOS leaves it out of recordings, as an app can ask that for
/// its own windows. It takes the mouse, so that a click never reaches what lies behind; `EventTap.onRedirect` gives the event to
/// the real window.
@MainActor
public final class PrivateMirror {
    private let panel = Panel()
    private var shown: (frame: CGRect, layer: Int, front: [WindowID])?

    public init() {}

    public var scale: CGFloat { panel.backingScaleFactor }
    public var number: Int { panel.windowNumber }

    /// `frame` is in Accessibility coordinates. `front` are the windows in front of the real one: when they change, the picture goes
    /// right behind them again. The real window cannot be the measure: macOS orders nothing by a window on another Space.
    /// `owner`: this is a menu or a popup, and goes above that picture.
    public func show(at frame: CGRect, layer: Int, front: [WindowID], owner: PrivateMirror? = nil) {
        if let shown, shown == (frame, layer, front) { return }
        let reorder = shown?.layer != layer || shown?.front != front
        if shown?.frame != frame { panel.setFrame(Displays.cocoaRect(frame), display: false) }
        shown = (frame, layer, front)
        guard reorder else { return }
        panel.level = NSWindow.Level(rawValue: layer)
        if let owner, owner.panel.level == panel.level {
            panel.order(.above, relativeTo: owner.number)
        } else if let last = front.last {
            panel.order(.below, relativeTo: Int(last))
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// Only the place: the order stays.
    public func move(to frame: CGRect) {
        guard let shown, shown.frame != frame else { return }
        self.shown = (frame, shown.layer, shown.front)
        panel.setFrame(Displays.cocoaRect(frame), display: false)
    }

    public func hide() {
        shown = nil
        panel.orderOut(nil)
    }

    public func draw(_ picture: Any) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.contentView?.layer?.contents = picture
        CATransaction.commit()
    }
}

/// Never key, never main: the app of the real window keeps the focus.
private final class Panel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        sharingType = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary]
        contentView?.wantsLayer = true
        contentView?.layer?.contentsGravity = .resize
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
