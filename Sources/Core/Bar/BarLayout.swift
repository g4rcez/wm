import Foundation

/// The text style that a node ends up with.
public struct BarTextStyle: Sendable, Equatable {
    /// `nil`: no node set one.
    public var color: Color?
    /// The node or one of its containers has a `material`.
    public var onGlass = false
    public var font: String?
    public var size: Double
    public var weight: BarStyle.Weight

    public static let standard = BarTextStyle(color: nil, font: nil, size: 13, weight: .medium)
    private static let plain = Color(red: 0.8, green: 0.84, blue: 0.96)

    /// The color to draw with. `nil`: the label color of the system, which follows what is under the glass.
    public var paint: Color? { color ?? (onGlass ? nil : Self.plain) }

    public init(color: Color?, font: String?, size: Double, weight: BarStyle.Weight) {
        self.color = color
        self.font = font
        self.size = size
        self.weight = weight
    }

    func applying(_ style: BarStyle) -> BarTextStyle {
        var result = BarTextStyle(
            color: style.color ?? color, font: style.font ?? font, size: style.fontSize ?? size, weight: style.fontWeight ?? weight)
        result.onGlass = onGlass || style.material != nil
        return result
    }
}

/// A node and its place inside the bar, origin at the top left.
public struct BarFrame: Sendable, Equatable {
    public var node: BarNode
    public var frame: CGRect
    public var text: BarTextStyle
}

/// Places the nodes of a bar. `measure` gives the size of the content of a `text`, `icon` or `image`.
public struct BarLayout {
    private let vertical: Bool
    private let measure: (BarNode, BarTextStyle) -> CGSize

    public init(vertical: Bool, measure: @escaping (BarNode, BarTextStyle) -> CGSize) {
        self.vertical = vertical
        self.measure = measure
    }

    /// The frames in the order to draw them: a container comes before its children. The start group is at the start of the
    /// bar, the end group at its end and the center group at the middle of the whole bar. `notch` is the notch of the display
    /// in the coordinates of the bar: nothing of a horizontal bar that it is on goes under it.
    public func frames(of bar: BarSpec, in size: CGSize, notch: CGRect? = nil) -> [BarFrame] {
        let text = BarTextStyle.standard.applying(bar.style)
        let bounds = CGRect(origin: .zero, size: size)
        let content = inset(bounds, bar.style.padding)
        var result: [BarFrame] = []
        let groups = [bar.start, bar.center, bar.end].map {
            BarNode(kind: .box, style: BarStyle(spacing: bar.style.spacing), children: $0)
        }
        var lengths = groups.map { main(self.size(of: $0, text)) }
        if !vertical, let notch, notch.intersects(bounds) {
            for (group, x, width) in around(notch, groups, lengths, in: content, spacing: bar.style.spacing, text) {
                arrangeChildren(of: group, in: CGRect(x: x, y: content.minY, width: width, height: content.height), text, into: &result)
            }
            return result
        }
        // The end group comes first: the start group gets the room that is left, and cuts its last texts.
        if lengths[2] > 0 { lengths[0] = min(lengths[0], max(0, main(content.size) - lengths[2] - bar.style.spacing)) }
        for (index, group) in groups.enumerated() {
            let length = lengths[index]
            let origin: CGFloat = switch index {
            case 0: vertical ? content.minY : content.minX
            case 1: ((vertical ? bounds.height : bounds.width) - length) / 2
            default: (vertical ? content.maxY : content.maxX) - length
            }
            let frame = vertical
                ? CGRect(x: content.minX, y: origin, width: content.width, height: length)
                : CGRect(x: origin, y: content.minY, width: length, height: content.height)
            arrangeChildren(of: group, in: frame, text, into: &result)
        }
        return result
    }

    /// The panel of a `popup`: its size, and the frames of the node and of what is in it.
    public func frames(popup node: BarNode, in bar: BarSpec) -> (size: CGSize, frames: [BarFrame]) {
        let text = BarTextStyle.standard.applying(bar.style).applying(node.style)
        let size = size(of: node, text)
        let frame = CGRect(origin: .zero, size: size)
        var result = [BarFrame(node: node, frame: frame, text: text)]
        arrangeChildren(of: node, in: frame, text, into: &result)
        return (size, result)
    }

    /// The deepest node under `point` that handles `event`.
    public static func hit(_ frames: [BarFrame], at point: CGPoint, event: BarNode.Event) -> Int? {
        frames.last { $0.frame.contains(point) && $0.node.events.contains(event) }?.node.key
    }

    /// The node that takes a drop at `point`: the one under it, else the nearest along the bar within `reach`. An empty
    /// group takes no room (a tray with all its icons in its panel), so only this lets a drop next to it reach it.
    public static func drop(_ frames: [BarFrame], at point: CGPoint, vertical: Bool, reach: CGFloat = 16) -> Int? {
        if let key = hit(frames, at: point, event: .drop) { return key }
        var best: (key: Int, distance: CGFloat)?
        for item in frames where item.node.events.contains(.drop) {
            let (low, high, at) = vertical ? (item.frame.minY, item.frame.maxY, point.y) : (item.frame.minX, item.frame.maxX, point.x)
            let distance = max(low - at, at - high, 0)
            // On a tie the later node wins: the one that comes after, as the empty group after its button.
            if distance <= reach, distance <= best?.distance ?? .infinity { best = (item.node.key, distance) }
        }
        return best?.key
    }

    /// Where the groups of a horizontal bar go around `notch`. The center group has no middle there, so it joins the end group,
    /// before it and right of the notch. What of the end group does not fit with it goes on at the left of the notch.
    private func around(
        _ notch: CGRect, _ groups: [BarNode], _ lengths: [CGFloat], in content: CGRect, spacing: CGFloat, _ text: BarTextStyle
    ) -> [(group: BarNode, x: CGFloat, width: CGFloat)] {
        let gap = { (length: CGFloat) in length > 0 ? length + spacing : 0 }
        let right = max(0, content.maxX - notch.maxX)
        let center = min(lengths[1], right)
        let room = max(0, right - gap(center))
        let parts: (before: BarNode?, after: BarNode?) = lengths[2] > room ? split(groups[2], room: room, text) : (nil, groups[2])
        let over = parts.before.map { size(of: $0, text).width } ?? 0
        let end = parts.after.map { size(of: $0, text).width } ?? 0

        var result = [(group: groups[0], x: content.minX, width: min(lengths[0], max(0, notch.minX - content.minX - gap(over))))]
        if center > 0 { result.append((groups[1], content.maxX - gap(end) - center, center)) }
        if let node = parts.before { result.append((node, notch.minX - over, over)) }
        if let node = parts.after { result.append((node, content.maxX - end, end)) }
        return result
    }

    /// Cuts a row in two: `after` is the last of it that fits in `room`, `before` is the rest. A row inside it with no look and
    /// no click of its own, such as the tray, is cut between its children too.
    private func split(_ node: BarNode, room: CGFloat, _ inherited: BarTextStyle) -> (before: BarNode?, after: BarNode?) {
        let text = inherited.applying(node.style)
        let children = node.children.filter { !$0.style.hidden }
        var used = node.style.padding.left + node.style.padding.right
        var fitting: [BarNode] = []
        var rest = children[...]
        var left: [BarNode] = []
        var taken = false
        while let child = rest.last {
            let width = size(of: child, text).width
            let space = taken && width > 0 ? node.style.spacing : 0
            if used + space + width <= room {
                used += space + width
                taken = taken || width > 0
                fitting.insert(child, at: 0)
                rest.removeLast()
                continue
            }
            if canSplit(child) {
                let parts = split(child, room: room - used - space, text)
                if let part = parts.after { fitting.insert(part, at: 0) }
                if let part = parts.before { left = [part] }
                rest.removeLast()
            }
            break
        }
        func holding(_ children: [BarNode]) -> BarNode? {
            guard !children.isEmpty else { return nil }
            var copy = node
            copy.children = children
            return copy
        }
        return (holding(rest + left), holding(fitting))
    }

    private func canSplit(_ node: BarNode) -> Bool {
        let style = node.style
        return (node.kind == .row || node.kind == .box) && node.popup.isEmpty && node.events.isSubset(of: [.drop])
            && style.background == nil && style.material == nil && style.borderWidth == 0 && style.grow == nil
            && style.width == nil && style.minWidth == nil && style.maxWidth == nil
    }

    private func isVertical(_ node: BarNode) -> Bool {
        node.kind == .column || (node.kind == .box && vertical)
    }

    private func main(_ size: CGSize) -> CGFloat { vertical ? size.height : size.width }

    private func inset(_ rect: CGRect, _ padding: BarInsets) -> CGRect {
        CGRect(
            x: rect.minX + padding.left, y: rect.minY + padding.top,
            width: max(0, rect.width - padding.left - padding.right), height: max(0, rect.height - padding.top - padding.bottom))
    }

    private func size(of node: BarNode, _ inherited: BarTextStyle) -> CGSize {
        let style = node.style
        guard !style.hidden else { return .zero }
        let text = inherited.applying(style)
        var size: CGSize
        switch node.kind {
        case .text, .icon, .image, .alias, .slider:
            size = measure(node, text)
        case .spacer:
            size = .zero
        case .row, .column, .box:
            let column = isVertical(node)
            let children = node.children.filter { !$0.style.hidden }
            let sizes = children.map { self.size(of: $0, text) }
            let taking = zip(children, sizes).filter { takesRoom($0, $1, column: column) }.count
            let along = sizes.reduce(0) { $0 + (column ? $1.height : $1.width) } + style.spacing * CGFloat(max(0, taking - 1))
            let across = sizes.map { column ? $0.width : $0.height }.max() ?? 0
            size = column ? CGSize(width: across, height: along) : CGSize(width: along, height: across)
        }
        // An empty node takes no room, so its padding does not either.
        if size != .zero || node.kind == .spacer {
            size.width += style.padding.left + style.padding.right
            size.height += style.padding.top + style.padding.bottom
        }
        size.width = style.width ?? min(max(size.width, style.minWidth ?? 0), style.maxWidth ?? .infinity)
        size.height = style.height ?? min(max(size.height, style.minHeight ?? 0), style.maxHeight ?? .infinity)
        return size
    }

    private func grow(_ node: BarNode) -> Double { node.style.grow ?? (node.kind == .spacer ? 1 : 0) }

    /// Only the children that take room have the spacing around them: an empty label does not push its icon aside.
    private func takesRoom(_ node: BarNode, _ size: CGSize, column: Bool) -> Bool {
        (column ? size.height : size.width) > 0 || grow(node) > 0
    }

    private func arrangeChildren(of node: BarNode, in rect: CGRect, _ text: BarTextStyle, into result: inout [BarFrame]) {
        let column = isVertical(node)
        let content = inset(rect, node.style.padding)
        let children = node.children.filter { !$0.style.hidden }
        let sizes = children.map { size(of: $0, text) }
        let grows = children.map(grow)
        let taking = zip(children, sizes).map { takesRoom($0, $1, column: column) }
        let used = sizes.reduce(0) { $0 + (column ? $1.height : $1.width) }
            + node.style.spacing * CGFloat(max(0, taking.filter { $0 }.count - 1))
        let room = column ? content.height : content.width
        let free = max(0, room - used)
        // What does not fit comes off the last texts and containers first; icons and images keep their size.
        var overflow = max(0, used - room)
        var lengths = sizes.map { column ? $0.height : $0.width }
        for index in children.indices.reversed() where ![.icon, .image, .alias, .slider].contains(children[index].kind) {
            let cut = min(overflow, lengths[index])
            lengths[index] -= cut
            overflow -= cut
        }
        let totalGrow = grows.reduce(0, +)
        var position = column ? content.minY : content.minX
        for (index, child) in children.enumerated() {
            let length = lengths[index] + (totalGrow > 0 ? free * grows[index] / totalGrow : 0)
            let available = column ? content.width : content.height
            let wanted = column ? sizes[index].width : sizes[index].height
            let across = node.style.align == .stretch ? available : min(wanted, available)
            let offset: CGFloat = switch node.style.align {
            case .start, .stretch: 0
            case .center: (available - across) / 2
            case .end: available - across
            }
            let frame = column
                ? CGRect(x: content.minX + offset, y: position, width: across, height: length)
                : CGRect(x: position, y: content.minY + offset, width: length, height: across)
            let style = text.applying(child.style)
            result.append(BarFrame(node: child, frame: frame, text: style))
            arrangeChildren(of: child, in: frame, style, into: &result)
            if taking[index] { position += length + node.style.spacing }
        }
    }
}

/// Where the panel of a popup of `size` goes: against the bar, `gap` points away, centred on the node that opened it, inside
/// `bounds` and inside the length of the bar.
public func placePopup(
    _ size: CGSize, anchor: CGRect, bar: CGRect, position: BarSpec.Position, in bounds: CGRect, gap: CGFloat = 0
) -> CGRect {
    func within(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(value, high)) }
    let along = bounds.intersection(bar.insetBy(dx: position.isVertical ? 0 : -1, dy: position.isVertical ? -1 : 0))
    let x = within(anchor.midX - size.width / 2, max(bounds.minX, along.minX), min(bounds.maxX, along.maxX) - size.width)
    let y = within(anchor.midY - size.height / 2, max(bounds.minY, along.minY), min(bounds.maxY, along.maxY) - size.height)
    let origin: CGPoint = switch position {
    case .top: CGPoint(x: x, y: bar.maxY + gap)
    case .bottom: CGPoint(x: x, y: bar.minY - size.height - gap)
    case .left: CGPoint(x: bar.maxX + gap, y: y)
    case .right: CGPoint(x: bar.minX - size.width - gap, y: y)
    }
    return CGRect(origin: origin, size: size)
}

/// Where each bar goes in the work area of a display, and the area that is left for windows. Bars take their edge in the
/// order of the list; one that does not `reserve` leaves the area as it was.
public func placeBars(_ bars: [BarSpec], in area: CGRect) -> (frames: [CGRect], remaining: CGRect) {
    var remaining = area
    let frames = bars.map { bar in
        let margin = bar.margin, size = bar.size
        let inner = remaining.insetBy(dx: margin, dy: margin)
        let frame: CGRect = switch bar.position {
        case .top: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: size)
        case .bottom: CGRect(x: inner.minX, y: inner.maxY - size, width: inner.width, height: size)
        case .left: CGRect(x: inner.minX, y: inner.minY, width: size, height: inner.height)
        case .right: CGRect(x: inner.maxX - size, y: inner.minY, width: size, height: inner.height)
        }
        if bar.reserve {
            let taken = size + margin
            switch bar.position {
            case .top: remaining = CGRect(x: remaining.minX, y: remaining.minY + taken, width: remaining.width, height: remaining.height - taken)
            case .bottom: remaining.size.height -= taken
            case .left: remaining = CGRect(x: remaining.minX + taken, y: remaining.minY, width: remaining.width - taken, height: remaining.height)
            case .right: remaining.size.width -= taken
            }
        }
        return frame
    }
    return (frames, remaining)
}
