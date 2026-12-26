import AppKit
import Core
import PrivateApi

/// One bar on one display. `frame`, `bounds` (the display) and `notch` are in screen coordinates, origin at the top left.
public struct BarPlacement: Sendable, Equatable {
    public var display: UInt32
    public var index: Int
    public var frame: CGRect
    public var bounds: CGRect
    public var bar: BarSpec
    public var notch: CGRect?

    public init(display: UInt32, index: Int, frame: CGRect, bounds: CGRect, bar: BarSpec, notch: CGRect? = nil) {
        self.display = display
        self.index = index
        self.frame = frame
        self.bounds = bounds
        self.bar = bar
        self.notch = notch
    }
}

/// A picture of a menu extra and its size in points.
public struct BarPicture: @unchecked Sendable {
    public var image: CGImage
    public var size: CGSize

    public init(image: CGImage, size: CGSize) {
        self.image = image
        self.size = size
    }
}

/// What goes with a mouse event.
public enum BarEventDetail: Sendable, Equatable {
    /// `frame`: the node on screen, origin at the top left.
    case click(button: String, frame: CGRect)
    case scroll(delta: Int)
    case hover(inside: Bool)
    /// `after`: the pointer was in the second half of the node, along the bar (or along a row of a popup).
    case drop(data: String, after: Bool)
    /// A slider was moved to this value, 0 to 100.
    case change(value: Int)
}

/// The panels of the bars: one for each bar on each display it shows on, one for an open popup, and the picture of a node
/// that is dragged. They take the mouse and never the keyboard.
@MainActor
public final class BarOverlay {
    public typealias Handler = @MainActor (_ key: Int, _ event: BarNode.Event, _ detail: BarEventDetail) -> Void

    private struct Slot: Hashable {
        var display: UInt32
        var index: Int
    }

    private struct Entry {
        var panel: BarPanel
        var view: BarView
        var placement: BarPlacement
    }

    private var entries: [Slot: Entry] = [:]
    private var pictures: [String: BarPicture] = [:]
    private var popup: (panel: BarPanel, view: BarView, slot: Slot, key: Int)?
    /// The popup was just opened: its next placement grows it out of the bar.
    private var opening = false
    private var dragged: (panel: NSPanel, data: String)?
    /// Sees the clicks outside wm, which close the popup.
    private var monitor: Any?
    private let handler: Handler

    public init(handler: @escaping Handler) { self.handler = handler }

    public func show(pictures: [String: BarPicture] = [:], _ placements: [BarPlacement]) {
        self.pictures = pictures
        let wanted = Set(placements.map { Slot(display: $0.display, index: $0.index) })
        for slot in entries.keys where !wanted.contains(slot) { entries.removeValue(forKey: slot)?.panel.orderOut(nil) }
        for placement in placements {
            let slot = Slot(display: placement.display, index: placement.index)
            let entry = entries[slot] ?? makeEntry(placement)
            entries[slot] = Entry(panel: entry.panel, view: entry.view, placement: placement)
            entry.panel.setFrame(Displays.cocoaRect(placement.frame), display: false)
            entry.view.frame = CGRect(origin: .zero, size: placement.frame.size)
            let notch = placement.notch?.offsetBy(dx: -placement.frame.minX, dy: -placement.frame.minY)
            entry.view.show(placement.bar, pictures: pictures, notch: notch)
            entry.panel.orderFrontRegardless()
            entry.panel.blur = placement.bar.blur
        }
        updatePopup()
    }

    private func makeEntry(_ placement: BarPlacement) -> Entry {
        let panel = BarPanel()
        let view = BarView(overlay: self)
        panel.contentView = BarSurface(view)
        return Entry(panel: panel, view: view, placement: placement)
    }

    // MARK: Events

    fileprivate func send(_ key: Int, _ event: BarNode.Event, _ detail: BarEventDetail) { handler(key, event, detail) }

    fileprivate func clicked(_ item: BarFrame?, in view: BarView, button: String) {
        if view === popup?.view {
            guard let item else { return }
            send(item.node.key, .click, .click(button: button, frame: screenFrame(item.frame, in: view)))
            // The menu of a menu extra opens at the real icon: the popup is done. So is a node that says so.
            if item.node.kind == .alias || item.node.closesPopup { closePopup() }
            return
        }
        guard let item, let slot = entries.first(where: { $0.value.view === view })?.key else { return closePopup() }
        let isOpen = popup?.slot == slot && popup?.key == item.node.key
        let frame = screenFrame(item.frame, in: view)
        closePopup()
        send(item.node.key, .click, .click(button: button, frame: frame))
        if !item.node.popup.isEmpty, !isOpen { openPopup(slot, key: item.node.key) }
    }

    private func screenFrame(_ rect: CGRect, in view: BarView) -> CGRect {
        guard let window = view.window else { return rect }
        return Displays.cocoaRect(window.convertToScreen(view.convert(rect, to: nil)))
    }

    /// While on, clicks go through the bars and the popup to what is under them: the real icons of the menu bar.
    public func passThrough(_ on: Bool) {
        for entry in entries.values { entry.panel.ignoresMouseEvents = on }
        popup?.panel.ignoresMouseEvents = on
    }

    // MARK: Popup

    private func openPopup(_ slot: Slot, key: Int) {
        let panel = BarPanel()
        let view = BarView(overlay: self)
        panel.contentView = BarSurface(view)
        popup = (panel, view, slot, key)
        opening = true
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePopup() }
        }
        updatePopup()
    }

    /// Draws the open popup again, where the node that opened it is now. It closes when that node is gone.
    private func updatePopup() {
        guard let popup else { return }
        guard let entry = entries[popup.slot], let anchor = entry.view.frame(of: popup.key), let node = anchor.node.popup.first
        else { return closePopup() }
        let position = entry.placement.bar.position
        let size = popup.view.show(popup: node, in: entry.placement.bar, pictures: pictures, attachedTo: position)
        // Nothing in it yet.
        guard size.width > 0, size.height > 0 else { return popup.panel.orderOut(nil) }
        let bar = entry.placement.frame
        let frame = Displays.cocoaRect(placePopup(
            size, anchor: anchor.frame.offsetBy(dx: bar.minX, dy: bar.minY), bar: bar, position: position, in: entry.placement.bounds))
        // A popup with its own glass has the blur of the glass.
        let blur = node.style.material == nil ? entry.placement.bar.blur : 0
        guard opening, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            popup.panel.setFrame(frame, display: true)
            popup.panel.alphaValue = 1
            popup.panel.orderFrontRegardless()
            LayerSpaces.lift(popup.panel)
            popup.panel.blur = blur
            return
        }
        // It grows out of the edge of the bar that it touches.
        opening = false
        var start = frame
        switch position {
        case .top: start = NSRect(x: frame.minX, y: frame.maxY, width: frame.width, height: 0)
        case .bottom: start.size.height = 0
        case .left: start.size.width = 0
        case .right: start = NSRect(x: frame.maxX, y: frame.minY, width: 0, height: frame.height)
        }
        popup.panel.setFrame(start, display: false)
        popup.panel.alphaValue = 0
        popup.panel.orderFrontRegardless()
        LayerSpaces.lift(popup.panel)
        popup.panel.blur = blur
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            popup.panel.animator().setFrame(frame, display: true)
            popup.panel.animator().alphaValue = 1
        }
    }

    private func closePopup() {
        if let panel = popup?.panel {
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                panel.orderOut(nil)
            } else {
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; panel.animator().alphaValue = 0 }, completionHandler: {
                    MainActor.assumeIsolated { panel.orderOut(nil) }
                })
            }
        }
        popup = nil
        opening = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    // MARK: Drag and drop

    fileprivate func beginDrag(_ data: String, picture: NSImage) {
        endDrag(drop: false)
        let panel = BarPanel()
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.85
        let view = NSImageView(image: picture)
        panel.contentView = view
        panel.setContentSize(picture.size)
        dragged = (panel, data)
        drag()
        panel.orderFrontRegardless()
    }

    /// The node under the pointer that takes a drop, in any bar or in the open popup.
    private func target() -> (view: BarView, key: Int, after: Bool)? {
        let pointer = NSEvent.mouseLocation
        var views = entries.values.map { ($0.panel as NSPanel, $0.view, $0.placement.bar.position.isVertical) }
        // The popup is on top of the bars, and its rows run across.
        if let popup { views.insert((popup.panel, popup.view, false), at: 0) }
        for (panel, view, vertical) in views where panel.isVisible && panel.frame.contains(pointer) {
            let local = view.convert(panel.convertPoint(fromScreen: pointer), from: nil)
            guard let key = view.dropKey(at: local, vertical: vertical), let frame = view.frame(of: key)?.frame else { continue }
            return (view, key, vertical ? local.y > frame.midY : local.x > frame.midX)
        }
        return nil
    }

    fileprivate func drag() {
        guard let dragged else { return }
        let pointer = NSEvent.mouseLocation, size = dragged.panel.frame.size
        dragged.panel.setFrameOrigin(NSPoint(x: pointer.x - size.width / 2, y: pointer.y - size.height / 2))
        let found = target()
        for view in entries.values.map(\.view) + [popup?.view].compactMap({ $0 }) {
            view.dropTarget = view === found?.view ? found?.key : nil
        }
    }

    fileprivate func endDrag(drop: Bool = true) {
        guard let dragged else { return }
        dragged.panel.orderOut(nil)
        self.dragged = nil
        let found = target()
        for view in entries.values.map(\.view) + [popup?.view].compactMap({ $0 }) { view.dropTarget = nil }
        if drop, let found { send(found.key, .drop, .drop(data: dragged.data, after: found.after)) }
    }
}

private final class BarPanel: NSPanel {
    /// The radius of the blur behind what the panel draws. Set it once the panel is on screen.
    // shortcut: the window server leaves a faint fringe on round corners; mask our own backdrop view if it shows too much.
    var blur = 0 {
        didSet { if blur != oldValue { wm_set_window_blur(UInt32(windowNumber), Int32(blur)) } }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        // Over the windows, over the cover of the menu bar and under the menus. A native fullscreen space has no bar.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Draws a bar, or the popup of a node, and reads the mouse.
final class BarView: NSView {
    private var bar = BarSpec()
    private var frames: [BarFrame] = []
    private var hovered: Int?
    private var scrolled: CGFloat = 0
    private var images: [String: NSImage] = [:]
    private var pictures: [String: BarPicture] = [:]
    /// By bundle id; `nil` inside for an app that is not installed.
    private var appIcons: [String: NSImage?] = [:]
    /// Where the button went down, and the node under it that can be dragged.
    private var pressed: (point: CGPoint, item: BarFrame?)?
    /// For a popup: the edge of the bar that it touches, where its corners are square.
    private var attached: BarSpec.Position?
    private var dragging = false
    /// The slider that the button went down on, and the value that it sent last.
    private var sliding: (item: BarFrame, value: Int)?
    var dropTarget: Int? {
        didSet { if dropTarget != oldValue { needsDisplay = true } }
    }
    private weak var overlay: BarOverlay?
    weak var surface: BarSurface?

    init(overlay: BarOverlay) {
        self.overlay = overlay
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func layout(for bar: BarSpec) -> BarLayout {
        BarLayout(vertical: bar.position.isVertical) { [unowned self] node, text in measure(node, text) }
    }

    func show(_ bar: BarSpec, pictures: [String: BarPicture], notch: CGRect?) {
        self.bar = bar
        self.pictures = pictures
        frames = layout(for: bar).frames(of: bar, in: bounds.size, notch: notch)
        surface?.update(backdrop: bar.style, pills: frames)
        needsDisplay = true
    }

    /// Shows the tree of a popup of `bar` and gives its size.
    func show(popup node: BarNode, in bar: BarSpec, pictures: [String: BarPicture], attachedTo edge: BarSpec.Position) -> CGSize {
        self.pictures = pictures
        attached = edge
        // A popup takes the look of the bar that its node does not set. A node with its own glass does not take the tint of the
        // bar. It reads the same in a bar of any edge.
        var root = node
        root.style.material = node.style.material ?? bar.style.material
        root.style.background = node.style.background ?? (node.style.material == nil ? bar.style.background : nil)
        var look = bar
        look.position = .top
        look.style.background = nil
        look.style.borderWidth = 0
        self.bar = look
        let placed = layout(for: look).frames(popup: root, in: look)
        frames = placed.frames
        surface?.update(backdrop: nil, pills: frames)
        needsDisplay = true
        return placed.size
    }

    func frame(of key: Int) -> BarFrame? { frames.first { $0.node.key == key } }

    func key(at point: CGPoint, handling event: BarNode.Event) -> Int? { BarLayout.hit(frames, at: point, event: event) }
    func dropKey(at point: CGPoint, vertical: Bool) -> Int? { BarLayout.drop(frames, at: point, vertical: vertical) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        fill(bounds, bar.style)
        for (index, item) in frames.enumerated() {
            if index == 0, let attached {
                fill(item.frame, item.node.style, square: attached)
                continue
            }
            fill(item.frame, item.node.style)
            switch item.node.kind {
            case .text: draw(item.node.content, item)
            case .icon:
                if let app = item.node.app, let image = appIcon(app) {
                    let room = inset(item.frame, item.node.style.padding)
                    let side = min(room.width, room.height)
                    image.draw(in: centered(CGSize(width: side, height: side), in: room), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                } else if let image = symbol(item.node, item.text) {
                    image.draw(in: centered(image.size, in: item.frame), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                } else {
                    draw(item.node.content, item)
                }
            case .image:
                guard let image = image(item.node.content) else { break }
                image.draw(in: inset(item.frame, item.node.style.padding), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            case .alias:
                guard let picture = pictures[item.node.content] else { break }
                let image = NSImage(cgImage: picture.image, size: picture.size)
                image.draw(in: inset(item.frame, item.node.style.padding), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            case .slider: drawSlider(item)
            case .row, .column, .box, .spacer: break
            }
        }
        let dropColor = bar.style.material == nil ? NSColor.white : .labelColor
        // A node too thin for an outline (an empty group) gets a line across the bar where the drop goes.
        if let dropTarget, let item = frame(of: dropTarget), item.frame.width < 4 || item.frame.height < 4 {
            dropColor.withAlphaComponent(0.85).setFill()
            if bounds.width >= bounds.height {
                NSRect(x: item.frame.midX - 1, y: bounds.minY + 5, width: 2, height: bounds.height - 10).fill()
            } else {
                NSRect(x: bounds.minX + 5, y: item.frame.midY - 1, width: bounds.width - 10, height: 2).fill()
            }
        } else if let dropTarget, let item = frame(of: dropTarget) {
            let radius = item.node.style.radius
            let outline = NSBezierPath(roundedRect: item.frame.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
            outline.lineWidth = 2
            dropColor.withAlphaComponent(0.85).setStroke()
            outline.stroke()
        }
    }

    /// A rectangle with round corners, except those on `square` (the side of a popup that touches the bar).
    private func path(_ rect: CGRect, radius: CGFloat, square: BarSpec.Position?) -> NSBezierPath {
        guard let square, radius > 0 else { return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius) }
        // The view is flipped: minY is the top.
        let corners: [(CGPoint, Bool)] = [
            (CGPoint(x: rect.minX, y: rect.minY), square == .top || square == .left),
            (CGPoint(x: rect.maxX, y: rect.minY), square == .top || square == .right),
            (CGPoint(x: rect.maxX, y: rect.maxY), square == .bottom || square == .right),
            (CGPoint(x: rect.minX, y: rect.maxY), square == .bottom || square == .left),
        ]
        let path = NSBezierPath()
        let r = min(radius, rect.width / 2, rect.height / 2)
        for index in corners.indices {
            let (corner, flat) = corners[index]
            let next = corners[(index + 1) % 4].0, last = corners[(index + 3) % 4].0
            func toward(_ point: CGPoint) -> CGPoint {
                let dx = point.x - corner.x, dy = point.y - corner.y, length = max(hypot(dx, dy), 1)
                return CGPoint(x: corner.x + dx / length * r, y: corner.y + dy / length * r)
            }
            let start = flat ? corner : toward(last)
            if index == 0 { path.move(to: start) } else { path.line(to: start) }
            if !flat { path.curve(to: toward(next), controlPoint1: corner, controlPoint2: corner) }
        }
        path.close()
        return path
    }

    private func fill(_ rect: CGRect, _ style: BarStyle, square: BarSpec.Position? = nil) {
        let path = path(rect, radius: style.radius, square: square)
        if let color = style.background {
            nsColor(color).setFill()
            path.fill()
        }
        if style.borderWidth > 0, let color = style.borderColor {
            let half = style.borderWidth / 2
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: half, dy: half), xRadius: style.radius, yRadius: style.radius)
            border.lineWidth = style.borderWidth
            nsColor(color).setStroke()
            border.stroke()
        }
    }

    private func draw(_ text: String, _ item: BarFrame) {
        let string = NSAttributedString(string: text, attributes: attributes(item.text))
        let rect = inset(item.frame, item.node.style.padding)
        let height = string.size().height
        string.draw(with: CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// A track with the part up to the value filled with the text color, and a round knob at the value.
    private func drawSlider(_ item: BarFrame) {
        let rect = inset(item.frame, item.node.style.padding)
        let value = CGFloat(Int(item.node.content) ?? 0) / 100
        let height: CGFloat = 4, knob: CGFloat = 12
        let track = CGRect(x: rect.minX + knob / 2, y: rect.midY - height / 2, width: max(0, rect.width - knob), height: height)
        let color = textColor(item.text)
        color.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: track, xRadius: height / 2, yRadius: height / 2).fill()
        color.setFill()
        NSBezierPath(roundedRect: CGRect(x: track.minX, y: track.minY, width: track.width * value, height: height), xRadius: height / 2, yRadius: height / 2).fill()
        NSBezierPath(ovalIn: CGRect(x: track.minX + track.width * value - knob / 2, y: rect.midY - knob / 2, width: knob, height: knob)).fill()
    }

    /// The value (0 to 100) of the slider of `item` at `point`.
    private func sliderValue(_ item: BarFrame, at point: CGPoint) -> Int {
        let rect = inset(item.frame, item.node.style.padding).insetBy(dx: 6, dy: 0)
        guard rect.width > 0 else { return 0 }
        return Int((max(0, min(1, (point.x - rect.minX) / rect.width)) * 100).rounded())
    }

    /// The part of the view in `rect`, as it looks now.
    private func picture(of rect: CGRect) -> NSImage? {
        guard let bitmap = bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        cacheDisplay(in: rect, to: bitmap)
        let image = NSImage(size: rect.size)
        image.addRepresentation(bitmap)
        return image
    }

    // MARK: Content

    private func nsColor(_ color: Color) -> NSColor {
        NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }

    private func textColor(_ text: BarTextStyle) -> NSColor { text.paint.map(nsColor) ?? .labelColor }

    private func font(_ text: BarTextStyle) -> NSFont {
        let weight: NSFont.Weight = switch text.weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        return text.font.flatMap { NSFont(name: $0, size: text.size) } ?? .systemFont(ofSize: text.size, weight: weight)
    }

    private func attributes(_ text: BarTextStyle) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return [.font: font(text), .foregroundColor: textColor(text), .paragraphStyle: paragraph]
    }

    private func symbol(_ node: BarNode, _ text: BarTextStyle) -> NSImage? {
        guard let name = node.symbol else { return nil }
        let configuration = NSImage.SymbolConfiguration(pointSize: text.size, weight: .medium)
            .applying(.init(paletteColors: [textColor(text)]))
        return NSImage(systemSymbolName: name, accessibilityDescription: name)?.withSymbolConfiguration(configuration)
    }

    private func appIcon(_ bundleID: String) -> NSImage? {
        if let cached = appIcons[bundleID] { return cached }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        appIcons[bundleID] = found
        return found
    }

    private func image(_ path: String) -> NSImage? {
        guard !path.isEmpty else { return nil }
        if let cached = images[path] { return cached }
        let found = NSImage(contentsOfFile: (path as NSString).expandingTildeInPath)
        images[path] = found
        return found
    }

    private func measure(_ node: BarNode, _ text: BarTextStyle) -> CGSize {
        if node.kind == .image {
            // As tall as the bar is thick, less a little room, unless the node says its size.
            guard let image = image(node.content), image.size.height > 0 else { return .zero }
            let side = max(0, min(bar.size - 8, node.style.height ?? .infinity))
            return CGSize(width: side * image.size.width / image.size.height, height: side)
        }
        if node.kind == .alias {
            // The size it has in the menu bar, made smaller when the bar is thinner.
            guard let size = pictures[node.content]?.size, size.width > 0, size.height > 0 else { return .zero }
            let scale = min(1, bar.size / (bar.position.isVertical ? size.width : size.height))
            return CGSize(width: size.width * scale, height: size.height * scale)
        }
        if node.kind == .slider { return CGSize(width: 140, height: 16) }
        if node.kind == .icon, let app = node.app, appIcon(app) != nil {
            let side = (text.size * 1.4).rounded()
            return CGSize(width: side, height: side)
        }
        if node.kind == .icon, let image = symbol(node, text) { return image.size }
        guard !node.content.isEmpty else { return .zero }
        let size = NSAttributedString(string: node.content, attributes: attributes(text)).size()
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    private func inset(_ rect: CGRect, _ padding: BarInsets) -> CGRect {
        CGRect(
            x: rect.minX + padding.left, y: rect.minY + padding.top,
            width: max(0, rect.width - padding.left - padding.right), height: max(0, rect.height - padding.top - padding.bottom))
    }

    private func centered(_ size: CGSize, in rect: CGRect) -> CGRect {
        CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// The deepest node under the pointer that takes a click.
    private func clickable(_ event: NSEvent) -> BarFrame? {
        let point = point(event)
        return frames.last { $0.frame.contains(point) && $0.node.events.contains(.click) }
    }

    /// The clicks and drags that wm posts on the real icons of the menu bar: they are not for the bar, even when one comes
    /// before the bar lets the mouse through.
    private func isOwn(_ event: NSEvent) -> Bool { event.cgEvent?.getIntegerValueField(.eventSourceUserData) == EventTap.ownEventTag }

    override func mouseDown(with event: NSEvent) {
        guard !isOwn(event) else { return }
        let point = point(event)
        let flags = event.modifierFlags
        let held: [String: NSEvent.ModifierFlags] = ["cmd": .command, "alt": .option, "ctrl": .control, "shift": .shift]
        func allowed(_ node: BarNode) -> Bool {
            node.dragModifiers.isEmpty || node.dragModifiers.contains { held[$0].map(flags.contains) ?? false }
        }
        pressed = (point, frames.last { $0.frame.contains(point) && $0.node.drag != nil && allowed($0.node) })
        if let slider = frames.last(where: { $0.frame.contains(point) && $0.node.kind == .slider && $0.node.events.contains(.change) }) {
            sliding = (slider, -1)
            slide(to: point)
        }
        dragging = false
    }

    /// Moves the slider under the button to `point`: it shows the value now and sends it when it changed.
    private func slide(to point: CGPoint) {
        guard var sliding, let index = frames.firstIndex(where: { $0.node.key == sliding.item.node.key }) else { return }
        let value = sliderValue(sliding.item, at: point)
        guard value != sliding.value else { return }
        sliding.value = value
        self.sliding = sliding
        frames[index].node.content = String(value)
        needsDisplay = true
        overlay?.send(sliding.item.node.key, .change, .change(value: value))
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isOwn(event) else { return }
        if sliding != nil { return slide(to: point(event)) }
        if dragging {
            overlay?.drag()
            return
        }
        // A few points of movement are still a click.
        let point = point(event)
        guard let pressed, let item = pressed.item, let data = item.node.drag,
              hypot(point.x - pressed.point.x, point.y - pressed.point.y) > 4, let picture = picture(of: item.frame)
        else { return }
        dragging = true
        overlay?.beginDrag(data, picture: picture)
    }

    override func mouseUp(with event: NSEvent) {
        guard !isOwn(event) else { return }
        let start = pressed?.point
        pressed = nil
        if sliding != nil {
            sliding = nil
            return
        }
        if dragging {
            dragging = false
            overlay?.endDrag()
            return
        }
        // A drag that did not move a node is not a click either: the button may come up over another node.
        let point = point(event)
        if let start, hypot(point.x - start.x, point.y - start.y) > 4 { return }
        overlay?.clicked(clickable(event), in: self, button: "left")
    }

    override func rightMouseUp(with event: NSEvent) { if !isOwn(event) { overlay?.clicked(clickable(event), in: self, button: "right") } }
    override func otherMouseUp(with event: NSEvent) { if !isOwn(event) { overlay?.clicked(clickable(event), in: self, button: "middle") } }

    override func scrollWheel(with event: NSEvent) {
        guard let key = key(at: point(event), handling: .scroll) else { return }
        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
        guard delta != 0 else { return }
        // A trackpad sends many small moves: one step for each 10 points. A wheel sends one event for each notch.
        scrolled += event.hasPreciseScrollingDeltas ? delta : delta > 0 ? 10 : -10
        guard abs(scrolled) >= 10 else { return }
        overlay?.send(key, .scroll, .scroll(delta: scrolled > 0 ? 1 : -1))
        scrolled = 0
    }

    override func mouseMoved(with event: NSEvent) { hover(key(at: point(event), handling: .hover)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }

    private func hover(_ key: Int?) {
        guard key != hovered else { return }
        if let hovered { overlay?.send(hovered, .hover, .hover(inside: false)) }
        hovered = key
        if let key { overlay?.send(key, .hover, .hover(inside: true)) }
    }
}
