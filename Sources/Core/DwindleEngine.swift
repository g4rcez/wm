import CoreGraphics

/// The side of `frame` that `point` is nearest to, measured along the diagonals of the frame (Hyprland's `smart_split`).
public func smartSplitSide(of frame: CGRect, at point: CGPoint) -> Direction {
    let dx = (point.x - frame.midX) / max(frame.width / 2, 1)
    let dy = (point.y - frame.midY) / max(frame.height / 2, 1)
    if abs(dx) > abs(dy) { return dx < 0 ? .left : .right }
    return dy < 0 ? .up : .down
}

/// The window whose frame contains `point`. Frames that share an edge both contain it; the lowest id wins, so the answer
/// does not depend on the order of a dictionary.
public func windowUnder(_ point: CGPoint, in frames: [WindowID: CGRect]) -> WindowID? {
    frames.filter { $0.value.contains(point) }.keys.min()
}

/// The `tiling` layout. Hyprland-style dwindle: a binary tree whose leaves are windows. A leaf can stand for a tab group:
/// windows that share the tile, of which the leaf is the one that shows.
public struct DwindleEngine: LayoutEngine {
    private var root: Node?
    /// The tab groups, each with two or more windows in tab order. Exactly one window of each is a leaf of the tree.
    private var groups: [[WindowID]] = []
    /// The windows by the time they had the focus, the latest first (not saved). It is also their order on the screen: when the tab
    /// that shows goes away, macOS shows the tab that was used before it.
    private var recent: [WindowID] = []
    /// The part of the tiling area that the windows fill, as fractions (`layout tile center`). `nil`: the whole area.
    private var frame: CGRect?
    private let splitRatio: Double
    private let preserveSplit: Bool
    private let newWindowFirst: Bool
    private let widthMultiplier: Double
    /// The side that the next new window takes (set by `preselect`; used once, not saved).
    private var preselected: Direction?

    public init(settings: Settings) {
        splitRatio = min(max(settings.tiling.splitRatio, 0.1), 0.9)
        preserveSplit = settings.tiling.preserveSplit
        newWindowFirst = settings.tiling.forceSplit == .first
        widthMultiplier = min(max(settings.tiling.splitWidthMultiplier, 0.1), 3)
    }

    /// The split tree, for saving. Settings are not part of it: they come from the config.
    public struct State: Codable, Sendable {
        fileprivate var root: Node?
        /// The frame of `layout tile center`; missing in a state that an older version saved.
        fileprivate var area: CGRect?
        /// The tab groups; missing when there are none, and in a state that an older version saved.
        fileprivate var groups: [[WindowID]]?
    }

    public init(settings: Settings, state: State) {
        self.init(settings: settings)
        root = state.root
        frame = state.area
        // A damaged file must not stop the start: each group needs its one leaf.
        let leaves = tiles
        groups = (state.groups ?? []).filter { group in group.count > 1 && group.filter(leaves.contains).count == 1 }
    }

    public var state: LayoutState { .tiling(State(root: root, area: frame, groups: groups.isEmpty ? nil : groups)) }

    /// The area that the tree fills: the tiling area, or the part of it that the frame names.
    private func region(in context: LayoutContext) -> CGRect {
        let whole = context.gaps.tilingArea(context.viewport)
        guard let frame else { return whole }
        return whole.scaled(by: frame)
    }

    public func templateError(_ template: SplitTemplate, focused: WindowID?) -> String? {
        // A frame keeps the windows as they are, so any number of them is fine.
        if template.isFrame { return nil }
        let count = tiles.count
        // Windows past the last cell float (the caller does that first); fewer windows fill the part of the pattern that
        // they can tile, and the other cells stay empty.
        if count >= template.count { return nil }
        if count == 0 || template.fit(count) != nil { return nil }
        return "the pattern '\(template.name)' has no tiled part for \(count) windows"
    }

    public var windows: [WindowID] { tiles.flatMap { tabs(of: $0) ?? [$0] } }

    public var tiles: [WindowID] { root?.windows ?? [] }

    public func tile(of window: WindowID) -> WindowID {
        tabs(of: window)?.first { root?.contains($0) == true } ?? window
    }

    public func tabs(of window: WindowID) -> [WindowID]? { groups.first { $0.contains(window) } }

    /// The window becomes the tab of its group that shows, which is also the one that the focus comes back to.
    private mutating func show(_ window: WindowID) {
        root = root?.relabeling([tile(of: window): window])
        recent.removeAll { $0 == window }
        recent.insert(window, at: 0)
    }

    /// The side that the next new window takes, when `preselect` set one.
    public var preselection: Direction? { preselected }

    public mutating func insert(_ window: WindowID, after anchor: WindowID?) {
        guard let current = root else {
            root = .leaf(window)
            return
        }
        let all = windows
        guard !all.contains(window) else { return }
        let target = tile(of: anchor.flatMap { all.contains($0) ? $0 : nil } ?? all[all.count - 1])
        // A preselected side decides the direction and the side, once; else `force_split` decides the side.
        let placement = preselected.map(Placement.init(side:)) ?? Placement(newFirst: newWindowFirst)
        preselected = nil
        root = current.inserting(window, at: target, ratio: splitRatio, placement: placement)
    }

    public mutating func remove(_ window: WindowID) {
        recent.removeAll { $0 == window }
        guard let at = groups.firstIndex(where: { $0.contains(window) }), let tab = groups[at].firstIndex(of: window) else {
            root = root?.removing(window)
            return
        }
        groups[at].remove(at: tab)
        // The tab that was used last takes the tile of the one that showed; without one, the next tab, or the last.
        let next = recent.first(where: groups[at].contains) ?? groups[at][min(tab, groups[at].count - 1)]
        root = root?.relabeling([window: next])
        if groups[at].count == 1 { groups.remove(at: at) }
    }

    public mutating func frames(in context: LayoutContext, focused: WindowID?) -> [WindowID: CGRect] {
        if let focused { show(focused) }
        var frames = tileFrames(in: context)
        for group in groups {
            let shared = frames[tile(of: group[0])]
            for tab in group { frames[tab] = shared }
        }
        return frames
    }

    /// The tabs of a group side by side in their tile, so that each one can be seen and picked.
    public func overview(in context: LayoutContext, focused: WindowID?) -> LayoutOverview {
        var copy = self
        var frames = copy.frames(in: context, focused: focused)
        for group in groups {
            guard let tile = frames[group[0]] else { continue }
            let share = 1 / CGFloat(group.count)
            for (index, tab) in group.enumerated() {
                let start = CGFloat(index) * share
                frames[tab] = tile.scaled(by: tile.width >= tile.height
                    ? CGRect(x: start, y: 0, width: share, height: 1) : CGRect(x: 0, y: start, width: 1, height: share))
            }
        }
        return LayoutOverview(frames: frames, viewports: [context.viewport])
    }

    /// The frame of every tile, under its window of `tiles`. It also fixes the direction of the splits that have none yet.
    private mutating func tileFrames(in context: LayoutContext) -> [WindowID: CGRect] {
        var cells: [WindowID: CGRect] = [:]
        let area = region(in: context)
        root?.layout(in: area, preserve: preserveSplit, widthMultiplier: widthMultiplier, into: &cells)
        return cells.mapValues { context.gaps.tile($0) }
    }

    public mutating func relabel(_ mapping: [WindowID: WindowID]) {
        root = root?.relabeling(mapping)
        groups = groups.map { $0.map { mapping[$0] ?? $0 } }
        // A window that takes the place of another takes its time too; two windows that swap keep their own.
        let known = Set(recent)
        recent = recent.map { old in mapping[old].flatMap { known.contains($0) ? nil : $0 } ?? old }
    }

    public mutating func swapTiles(_ a: WindowID, _ b: WindowID) {
        root = root?.swapping(tile(of: a), tile(of: b))
    }

    /// A tile is one place, however many tabs it has; a group is entered at the tab that showed last.
    public mutating func neighbor(of window: WindowID, _ direction: Direction, wrap: Bool, in context: LayoutContext) -> WindowID? {
        nearestWindow(from: tile(of: window), direction, in: tileFrames(in: context), wrap: wrap)
    }

    public mutating func perform(_ command: LayoutCommand, focused: WindowID?, in context: LayoutContext) -> Bool {
        guard command.isFinite else { return false }
        if command == .balance { return root?.balance() ?? false }
        if case .applyTemplate(let template) = command {
            // A template also sets the frame, so a grid after `center` fills the whole area again.
            let area: CGRect? = template.area == SplitTemplate.unit ? nil : template.area
            if template.isFrame {
                frame = area
                return true
            }
            let order = tiles
            if order.count < template.count {
                // Fewer windows than cells: they tile the part of the pattern that fits them, in the order of its cells.
                guard let fit = template.fit(order.count) else { return false }
                let unit = fit.cells.map { index -> CGRect in
                    let cell = template.cells[index]
                    return CGRect(
                        x: (cell.minX - fit.bounds.minX) / fit.bounds.width, y: (cell.minY - fit.bounds.minY) / fit.bounds.height,
                        width: cell.width / fit.bounds.width, height: cell.height / fit.bounds.height)
                }
                guard let tree = Node.partition(Array(zip(unit, order)), in: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return false }
                root = tree
                frame = template.area.scaled(by: fit.bounds)
                return true
            }
            guard order.count == template.count,
                  let tree = Node.partition(Array(zip(template.cells, order)), in: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return false }
            root = tree
            frame = area
            return true
        }
        if command == .releaseTemplate {
            let hadFrame = frame != nil
            frame = nil
            let order = tiles
            guard order.count > 1 else { return hadFrame }
            root = nil
            var previous: WindowID?
            for window in order {
                insert(window, after: previous)
                previous = window
            }
            return true
        }
        if command == .rotateLayout {
            guard tiles.count > 1 else { return false }
            // Orientations must be resolved before they can be flipped.
            _ = tileFrames(in: context)
            root?.flipSplits()
            return true
        }
        if case .rotate(let clockwise) = command {
            guard tiles.count > 1 else { return false }
            let ring = clockwiseRing(tileFrames(in: context))
            // Only the tree: a tab group goes with its tile.
            root = root?.relabeling(rotation(of: ring, clockwise: clockwise))
            return true
        }
        if case .preselect(let side) = command {
            preselected = side
            return true
        }
        guard let window = focused, windows.contains(window) else { return false }
        let focused = tile(of: window)

        switch command {
        case .stack(let direction):
            guard let target = neighbor(of: window, direction, wrap: false, in: context) else { return false }
            remove(window)
            if let at = groups.firstIndex(where: { $0.contains(target) }), let tab = groups[at].firstIndex(of: target) {
                groups[at].insert(window, at: tab + 1)
            } else {
                groups.append([target, window])
            }
            show(window)
            return true

        case .unstack(let direction):
            guard let other = tabs(of: window)?.first(where: { $0 != window }) else { return false }
            remove(window)
            root = root?.inserting(window, at: tile(of: other), ratio: splitRatio, placement: Placement(side: direction))
            return true

        case .toggleTabs:
            if let at = groups.firstIndex(where: { $0.contains(window) }) {
                let tabs = groups.remove(at: at)
                root = root?.relabeling([focused: tabs[0]])
                for (previous, tab) in zip(tabs, tabs.dropFirst()) {
                    root = root?.inserting(tab, at: previous, ratio: splitRatio, placement: Placement(newFirst: false))
                }
                return true
            }
            guard let joined = root?.collapseParent(of: window) else { return false }
            let members = joined.flatMap { tabs(of: $0) ?? [$0] }
            groups.removeAll { members.contains($0[0]) }
            groups.append(members)
            return true

        case .splitRatio(let value, let relative):
            return root?.updateParent(of: focused) { split, isSecond in
                let share = isSecond ? 1 - split.ratio : split.ratio
                let clamped = min(max(relative ? share + value : value, 0.1), 0.9)
                guard abs(clamped - share) > 1e-9 else { return false }
                split.ratio = isSecond ? 1 - clamped : clamped
                return true
            } ?? false

        case .moveToRoot:
            // Orientations must be resolved before the root can keep its direction.
            _ = tileFrames(in: context)
            guard let moved = root?.movedToRoot(focused) else { return false }
            root = moved
            return true

        case .move(let direction):
            guard let other = neighbor(of: focused, direction, wrap: false, in: context) else { return false }
            swapTiles(focused, other)
            return true

        case .resize(let dimension, let points):
            // Orientations must be resolved before the ancestors can be matched by axis.
            _ = tileFrames(in: context)
            let accept: (Orientation) -> Bool = switch dimension {
            case .width: { $0 == .horizontal }
            case .height: { $0 == .vertical }
            case .smart: { _ in true }
            }
            let area = region(in: context)
            return root?.resize(focused, in: area, accept: accept, points: points) ?? false

        case .resizeEdge(let direction, let points):
            guard points != 0 else { return false }
            // Orientations must be resolved before the ancestors can be matched by axis.
            _ = tileFrames(in: context)
            let area = region(in: context)
            return root?.resizeEdge(focused, in: area, direction: direction, points: points) ?? false

        case .resizeDirection(let direction, let points):
            guard points > 0 else { return false }
            _ = tileFrames(in: context)
            let area = region(in: context)
            return root?.resizeDirection(focused, in: area, direction: direction, points: points) ?? false

        case .toggleSplit:
            _ = tileFrames(in: context)
            return root?.updateParent(of: focused) { split, _ in
                split.orientation = split.orientation == .horizontal ? .vertical : .horizontal
                split.pinned = true
                return true
            } ?? false

        case .swapSplit:
            return root?.updateParent(of: focused) { split, _ in
                swap(&split.first, &split.second)
                return true
            } ?? false

        default:
            return false
        }
    }
}

extension DwindleEngine {
    /// `true` when the cells (fractions of the unit square) can be cut into a split tree with straight cuts.
    static func canPartition(_ cells: [CGRect]) -> Bool {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        return Node.partition(cells.enumerated().map { (rect: $0.element, window: WindowID($0.offset)) }, in: unit) != nil
    }
}

/// `.horizontal` puts the two children side by side, `.vertical` stacks them.
private struct Split: Sendable, Codable {
    /// `nil` until the first layout decides it.
    var orientation: Orientation?
    /// Set by `toggleSplit`: the orientation then stays even when `preserveSplit` is off.
    var pinned = false
    /// Share of the cell that `first` gets.
    var ratio: Double
    var first: Node
    var second: Node

    func cells(in cell: CGRect) -> (CGRect, CGRect) {
        if orientation == .horizontal {
            let width = cell.width * ratio
            return (
                CGRect(x: cell.minX, y: cell.minY, width: width, height: cell.height),
                CGRect(x: cell.minX + width, y: cell.minY, width: cell.width - width, height: cell.height)
            )
        }
        let height = cell.height * ratio
        return (
            CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: height),
            CGRect(x: cell.minX, y: cell.minY + height, width: cell.width, height: cell.height - height)
        )
    }
}

/// Where a new window goes when it splits a window: on the first or the second side, with a forced direction or not.
private struct Placement {
    var newFirst: Bool
    var orientation: Orientation?
}

private extension Placement {
    init(side: Direction) {
        self.init(newFirst: side == .left || side == .up, orientation: side.isHorizontal ? .horizontal : .vertical)
    }
}

private indirect enum Node: Sendable, Codable {
    case leaf(WindowID)
    case split(Split)

    var windows: [WindowID] {
        switch self {
        case .leaf(let window): [window]
        case .split(let split): split.first.windows + split.second.windows
        }
    }

    func contains(_ window: WindowID) -> Bool { windows.contains(window) }

    /// The tree for windows in cells that partition `region` with cuts through the whole region (every pattern of
    /// `SplitTemplate` does). Rows are cut first, then columns. Every split keeps its direction. `nil` when the cells
    /// cannot be cut that way.
    static func partition(_ cells: [(rect: CGRect, window: WindowID)], in region: CGRect) -> Node? {
        guard cells.count > 1 else { return cells.first.map { .leaf($0.window) } }
        let eps = 1e-9
        for orientation in [Orientation.vertical, .horizontal] {
            let stacked = orientation == .vertical
            let start = stacked ? region.minY : region.minX
            let size = stacked ? region.height : region.width
            for cut in cells.map({ stacked ? $0.rect.maxY : $0.rect.maxX }).sorted() where cut < start + size - eps {
                let low = cells.filter { (stacked ? $0.rect.maxY : $0.rect.maxX) <= cut + eps }
                let high = cells.filter { (stacked ? $0.rect.minY : $0.rect.minX) >= cut - eps }
                guard !low.isEmpty, low.count + high.count == cells.count else { continue }
                let lowRegion = stacked
                    ? CGRect(x: region.minX, y: region.minY, width: region.width, height: cut - start)
                    : CGRect(x: region.minX, y: region.minY, width: cut - start, height: region.height)
                let highRegion = stacked
                    ? CGRect(x: region.minX, y: cut, width: region.width, height: region.maxY - cut)
                    : CGRect(x: cut, y: region.minY, width: region.maxX - cut, height: region.height)
                guard let first = partition(low, in: lowRegion), let second = partition(high, in: highRegion) else { return nil }
                return .split(Split(orientation: orientation, pinned: true, ratio: Double((cut - start) / size), first: first, second: second))
            }
        }
        return nil
    }

    /// Every split switches between side by side and stacked, and keeps that direction from now on.
    mutating func flipSplits() {
        guard case .split(var split) = self else { return }
        split.orientation = split.orientation == .horizontal ? .vertical : .horizontal
        split.pinned = true
        split.first.flipSplits()
        split.second.flipSplits()
        self = .split(split)
    }

    /// `inColumn`: this node is in a stack of a column (a vertical split inside a side by side split that has a fixed direction, as
    /// every split of a tile pattern has). A window that opens there goes on stacking: the cell of one stack window is wide
    /// and short, and the aspect ratio would put the new window beside it, which turns the stack into a row.
    func inserting(_ window: WindowID, at target: WindowID, ratio: Double, placement: Placement, inColumn: Bool = false, inFixedRow: Bool = false) -> Node {
        switch self {
        case .leaf(let existing):
            guard existing == target else { return self }
            let stacked = inColumn && placement.orientation == nil
            let orientation = stacked ? .vertical : placement.orientation
            // `ratio` is the share that the window that was there keeps.
            let pinned = orientation != nil
            return placement.newFirst
                ? .split(Split(orientation: orientation, pinned: pinned, ratio: 1 - ratio, first: .leaf(window), second: self))
                : .split(Split(orientation: orientation, pinned: pinned, ratio: ratio, first: self, second: .leaf(window)))
        case .split(var split):
            let column = split.orientation == .vertical && (inFixedRow || inColumn)
            let fixedRow = split.pinned && split.orientation == .horizontal
            split.first = split.first.inserting(window, at: target, ratio: ratio, placement: placement, inColumn: column, inFixedRow: fixedRow)
            split.second = split.second.inserting(window, at: target, ratio: ratio, placement: placement, inColumn: column, inFixedRow: fixedRow)
            return .split(split)
        }
    }

    /// The window becomes a direct child of this root split and keeps its side; the rest of the tree is the other child.
    /// `nil` when it already is a direct child (or when this is not a split).
    func movedToRoot(_ window: WindowID) -> Node? {
        guard case .split(let split) = self else { return nil }
        if case .leaf(window) = split.first { return nil }
        if case .leaf(window) = split.second { return nil }
        guard let rest = removing(window) else { return nil }
        let inFirst = split.first.contains(window)
        return .split(Split(
            orientation: split.orientation, pinned: true, ratio: 0.5,
            first: inFirst ? .leaf(window) : rest, second: inFirst ? rest : .leaf(window)))
    }

    /// The split that directly holds `window` becomes one leaf, `window`. Returns the leaves that it had, or `nil` when no split
    /// holds the window.
    mutating func collapseParent(of window: WindowID) -> [WindowID]? {
        guard case .split(var split) = self else { return nil }
        let leaves = windows
        if case .leaf(window) = split.first {
            self = .leaf(window)
            return leaves
        }
        if case .leaf(window) = split.second {
            self = .leaf(window)
            return leaves
        }
        let result = split.first.contains(window) ? split.first.collapseParent(of: window) : split.second.collapseParent(of: window)
        self = .split(split)
        return result
    }

    /// The sibling of the removed leaf takes the place of its parent.
    func removing(_ window: WindowID) -> Node? {
        switch self {
        case .leaf(let existing):
            return existing == window ? nil : self
        case .split(var split):
            guard let first = split.first.removing(window) else { return split.second }
            guard let second = split.second.removing(window) else { return first }
            split.first = first
            split.second = second
            return .split(split)
        }
    }

    func swapping(_ a: WindowID, _ b: WindowID) -> Node {
        mappingLeaves { $0 == a ? b : $0 == b ? a : $0 }
    }

    func relabeling(_ mapping: [WindowID: WindowID]) -> Node {
        mappingLeaves { mapping[$0] ?? $0 }
    }

    /// The same tree with every window replaced by `transform(window)`.
    private func mappingLeaves(_ transform: (WindowID) -> WindowID) -> Node {
        switch self {
        case .leaf(let window): return .leaf(transform(window))
        case .split(var split):
            split.first = split.first.mappingLeaves(transform)
            split.second = split.second.mappingLeaves(transform)
            return .split(split)
        }
    }

    /// Resolves unresolved orientations from the aspect ratio of the cell, and fills `cells`.
    mutating func layout(in cell: CGRect, preserve: Bool, widthMultiplier: Double, into cells: inout [WindowID: CGRect]) {
        switch self {
        case .leaf(let window):
            cells[window] = cell
        case .split(var split):
            if split.orientation == nil || !(preserve || split.pinned) {
                split.orientation = cell.width * CGFloat(widthMultiplier) > cell.height ? .horizontal : .vertical
            }
            let (firstCell, secondCell) = split.cells(in: cell)
            split.first.layout(in: firstCell, preserve: preserve, widthMultiplier: widthMultiplier, into: &cells)
            split.second.layout(in: secondCell, preserve: preserve, widthMultiplier: widthMultiplier, into: &cells)
            self = .split(split)
        }
    }

    /// Gives every leaf the same size. Returns `true` when a ratio changed.
    mutating func balance() -> Bool {
        guard case .split(var split) = self else { return false }
        let target = Double(split.first.windows.count) / Double(windows.count)
        var changed = split.ratio != target
        split.ratio = target
        let first = split.first.balance()
        let second = split.second.balance()
        changed = changed || first || second
        self = .split(split)
        return changed
    }

    /// Runs `body` on the split that directly holds `window` (`isSecond` tells which side).
    mutating func updateParent(of window: WindowID, _ body: (inout Split, _ isSecond: Bool) -> Bool) -> Bool {
        guard case .split(var split) = self else { return false }
        let changed: Bool
        if case .leaf(window) = split.first {
            changed = body(&split, false)
        } else if case .leaf(window) = split.second {
            changed = body(&split, true)
        } else if split.first.contains(window) {
            changed = split.first.updateParent(of: window, body)
        } else {
            changed = split.second.updateParent(of: window, body)
        }
        self = .split(split)
        return changed
    }

    /// Changes the ratio of the nearest ancestor of `window` that `accept` allows. `points` is the growth of
    /// the window; the ratio changes by `points` divided by the ancestor cell size.
    mutating func resize(_ window: WindowID, in cell: CGRect, accept: (Orientation) -> Bool, points: CGFloat) -> Bool? {
        moveDivider(of: window, in: cell, points: points) { orientation, _ in accept(orientation) }
    }

    /// Moves the divider on the `direction` side of `window`: the nearest ancestor split on that axis where the window
    /// lies on the matching side (first child for right/down, second child for left/up). Returns `nil` when there
    /// is no such divider.
    mutating func resizeEdge(_ window: WindowID, in cell: CGRect, direction: Direction, points: CGFloat) -> Bool? {
        moveDivider(of: window, in: cell, points: points) { orientation, inSecond in
            (orientation == .horizontal) == direction.isHorizontal && inSecond == (direction == .left || direction == .up)
        }
    }

    /// Moves the divider of the nearest ancestor split on the axis of `direction` by `points` toward `direction`
    /// (right and down raise the ratio). When that ratio is clamped and does not change, the next ancestor is tried.
    /// `nil` when no ancestor is on that axis; else whether any ratio changed.
    mutating func resizeDirection(_ window: WindowID, in cell: CGRect, direction: Direction, points: CGFloat) -> Bool? {
        guard case .split(var split) = self, contains(window) else { return nil }
        let (firstCell, secondCell) = split.cells(in: cell)
        var result = split.second.contains(window)
            ? split.second.resizeDirection(window, in: secondCell, direction: direction, points: points)
            : split.first.resizeDirection(window, in: firstCell, direction: direction, points: points)
        if result != true, let orientation = split.orientation, (orientation == .horizontal) == direction.isHorizontal {
            let size = orientation == .horizontal ? cell.width : cell.height
            if size > 0 {
                let share = Double(points / size)
                let forward = direction == .right || direction == .down
                let ratio = min(max(split.ratio + (forward ? share : -share), 0.1), 0.9)
                result = ratio != split.ratio
                split.ratio = ratio
            }
        }
        self = .split(split)
        return result
    }

    /// Moves the divider of the nearest ancestor split of `window` that `accepts` (given its orientation and whether
    /// `window` lies in its second child). `nil` when no ancestor does; else whether the ratio changed.
    private mutating func moveDivider(
        of window: WindowID, in cell: CGRect, points: CGFloat, accepts: (Orientation, _ inSecond: Bool) -> Bool
    ) -> Bool? {
        guard case .split(var split) = self, contains(window) else { return nil }
        let (firstCell, secondCell) = split.cells(in: cell)
        let inSecond = split.second.contains(window)
        var result = inSecond
            ? split.second.moveDivider(of: window, in: secondCell, points: points, accepts: accepts)
            : split.first.moveDivider(of: window, in: firstCell, points: points, accepts: accepts)
        if result == nil, let orientation = split.orientation, accepts(orientation, inSecond) {
            let size = orientation == .horizontal ? cell.width : cell.height
            if size > 0 {
                let share = Double(points / size)
                let ratio = min(max(split.ratio + (inSecond ? -share : share), 0.1), 0.9)
                result = ratio != split.ratio
                split.ratio = ratio
            }
        }
        self = .split(split)
        return result
    }
}
