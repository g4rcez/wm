import AppKit
import Core

/// The workspaces as pills in the menu bar of macOS: the name of each one with the icons of its apps, and a highlight in the accent
/// color that slides to the workspace in focus. It is drawn in layers, and the status item that holds it gets the clicks.
@MainActor
public final class WorkspaceStrip: NSView {
    public struct Content: Equatable {
        /// What stands before the pills and opens the menu of wm: the layout, or the binding mode.
        public var lead: String
        /// The lead is a binding mode, `paused` or a waiting sequence: it takes the accent color.
        public var leadStandsOut: Bool
        public var pills: [WorkspacePill]

        public init(lead: String, leadStandsOut: Bool = false, pills: [WorkspacePill]) {
            self.lead = lead
            self.leadStandsOut = leadStandsOut
            self.pills = pills
        }
    }

    private static let pillHeight: CGFloat = 20
    private static let iconSide: CGFloat = 15
    private static let padding: CGFloat = 6
    private static let gap: CGFloat = 3
    private static let nameFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)

    private final class Pill {
        let box = CALayer()
        let name = CATextLayer()
        let more = CATextLayer()
        /// By process id.
        var icons: [Int32: CALayer] = [:]
    }

    private let highlight = CALayer()
    private let lead = CATextLayer()
    private var pills: [String: Pill] = [:]
    private var frames: [(name: String, frame: CGRect)] = []
    private var content = Content(lead: "", pills: [])
    private var pictures: [Int32: CGImage] = [:]

    /// The width that the content needs.
    public private(set) var width: CGFloat = 0

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Without this the slide of a pill that grows is cut at the old edge.
        layer?.masksToBounds = false
        for part in [highlight, lead] { layer?.addSublayer(part) }
        highlight.cornerRadius = 6
        highlight.cornerCurve = .continuous
        highlight.borderWidth = 1
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The status item gets the clicks.
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The workspace at a point of this view; `nil` is the part that opens the menu.
    public func workspace(at point: NSPoint) -> String? {
        frames.first { $0.frame.insetBy(dx: -Self.gap / 2, dy: -20).contains(point) }?.name
    }

    /// `duration` 0 changes at once.
    public func show(_ content: Content, duration: TimeInterval) {
        guard content != self.content else { return }
        self.content = content
        // A process id can come back as another app.
        let running = Set(content.pills.flatMap { $0.apps.map(\.pid) })
        pictures = pictures.filter { running.contains($0.key) }
        draw(duration: duration)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        draw(duration: 0)
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        draw(duration: 0)
    }

    public override func layout() {
        super.layout()
        draw(duration: 0)
    }

    private func draw(duration: TimeInterval) {
        var text = NSColor.labelColor.cgColor, accent = text, fill = text, focus = text
        effectiveAppearance.performAsCurrentDrawingAppearance {
            text = NSColor.labelColor.cgColor
            accent = NSColor.controlAccentColor.cgColor
            fill = NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor
            focus = NSColor.labelColor.withAlphaComponent(0.2).cgColor
        }
        let y = ((bounds.height - Self.pillHeight) / 2).rounded()
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1))

        let leadWidth = Self.width(content.lead, Self.nameFont)
        write(content.lead, in: lead, Self.nameFont, content.leadStandsOut ? accent : text)
        Self.withoutActions { lead.frame = Self.line(x: 2, width: leadWidth, Self.nameFont).offsetBy(dx: 0, dy: y) }
        var x = 2 + leadWidth + (leadWidth > 0 ? Self.gap * 2 : 0)

        var leaving = pills.filter { old in !content.pills.contains { $0.name == old.key } }.map(\.value.box)
        for name in pills.keys where !content.pills.contains(where: { $0.name == name }) { pills[name] = nil }
        frames = []
        for item in content.pills {
            let isNew = pills[item.name] == nil
            let pill = pills[item.name] ?? Pill()
            pills[item.name] = pill
            // `special:term` is `term`: the prefix is the same for all of them.
            let name = String((item.name.split(separator: ":").last ?? Substring(item.name)).prefix(StatusLabel.maxNameLength))
            let nameWidth = Self.width(name, Self.nameFont)
            write(name, in: pill.name, Self.nameFont, text)
            put(pill.name, in: pill.box, Self.line(x: Self.padding, width: nameWidth, Self.nameFont), duration)
            var end = Self.padding + nameWidth

            for pid in Set(pill.icons.keys).subtracting(item.apps.map(\.pid)) { pill.icons.removeValue(forKey: pid).map { leaving.append($0) } }
            for app in item.apps {
                let icon = pill.icons[app.pid] ?? CALayer()
                pill.icons[app.pid] = icon
                put(icon, in: pill.box, CGRect(x: end + Self.gap, y: (Self.pillHeight - Self.iconSide) / 2, width: Self.iconSide, height: Self.iconSide), duration)
                icon.contents = picture(app.pid)
                icon.contentsGravity = .resizeAspect
                icon.cornerRadius = 4
                icon.backgroundColor = app.isFocused ? focus : nil
                end += Self.gap + Self.iconSide
            }

            let more = item.hiddenApps > 0 ? "+\(item.hiddenApps)" : ""
            write(more, in: pill.more, Self.smallFont, text)
            let moreWidth = Self.width(more, Self.smallFont)
            put(pill.more, in: pill.box, Self.line(x: end + Self.gap, width: moreWidth, Self.smallFont), duration)
            end += (more.isEmpty ? 0 : Self.gap + moreWidth) + Self.padding

            let frame = CGRect(x: x, y: y, width: end, height: Self.pillHeight)
            put(pill.box, in: layer, frame, isNew ? duration : 0)
            pill.box.opacity = item.isCurrent ? 1 : 0.7
            frames.append((item.name, frame))
            x += end + Self.gap
        }
        width = max(x - (frames.isEmpty ? Self.gap * 2 : Self.gap) + 2, 12)
        // They fade where they are, and go when the others are in their place.
        for old in leaving {
            old.opacity = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { old.removeFromSuperlayer() }
        }

        let current = frames.first { frame in content.pills.contains { $0.isCurrent && $0.name == frame.name } }?.frame
        Self.withoutActions {
            highlight.backgroundColor = fill
            highlight.borderColor = accent
            // The first highlight has no place to slide from.
            if highlight.bounds.isEmpty, let current { highlight.frame = current }
        }
        if let current { highlight.frame = current }
        highlight.opacity = current == nil ? 0 : 1
    }

    /// Moves a layer, with the animation of the transaction. A new one starts at its place, small and clear.
    private func put(_ part: CALayer, in parent: CALayer?, _ frame: CGRect, _ duration: TimeInterval) {
        guard part.superlayer == nil else { return part.frame = frame }
        Self.withoutActions {
            part.contentsScale = scale
            part.frame = frame
            parent?.addSublayer(part)
        }
        guard duration > 0 else { return }
        for (key, start) in [("opacity", 0.0), ("transform.scale", 0.6)] {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = start
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            part.add(animation, forKey: "appear." + key)
        }
    }

    private func write(_ text: String, in part: CATextLayer, _ font: NSFont, _ color: CGColor) {
        Self.withoutActions {
            part.contentsScale = scale
            part.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color) ?? .labelColor])
        }
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func picture(_ pid: Int32) -> CGImage? {
        if let known = pictures[pid] { return known }
        var rect = CGRect(x: 0, y: 0, width: Self.iconSide * 2, height: Self.iconSide * 2)
        let image = NSRunningApplication(processIdentifier: pid)?.icon?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        pictures[pid] = image
        return image
    }

    private static func withoutActions(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The frame of one line of text, in the middle of a pill.
    private static func line(x: CGFloat, width: CGFloat, _ font: NSFont) -> CGRect {
        let height = ceil(font.ascender - font.descender)
        return CGRect(x: x, y: ((pillHeight - height) / 2).rounded(), width: width, height: height)
    }
}
