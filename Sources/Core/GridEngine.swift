import CoreGraphics
import Foundation

/// The `grid` layout (as in mango): every window has the same size, in rows from the top left. The number of columns and rows
/// follows the shape of the screen, and a last row that is not full sits in the middle.
public struct GridEngine: LayoutEngine {
    private var order: [WindowID] = []

    public init(settings: Settings) {}

    /// The order of the windows, for saving.
    public struct State: Codable, Sendable {
        fileprivate var order: [WindowID]
    }

    public init(settings: Settings, state: State) {
        order = state.order
    }

    public var state: LayoutState { .grid(State(order: order)) }

    public var windows: [WindowID] { order }

    public func templateError(_ template: SplitTemplate, focused: WindowID?) -> String? {
        "tile templates are for the tiling and scrolling layouts"
    }

    public mutating func insert(_ window: WindowID, after anchor: WindowID?) {
        guard !order.contains(window) else { return }
        if let anchor, let index = order.firstIndex(of: anchor) {
            order.insert(window, at: index + 1)
        } else {
            order.append(window)
        }
    }

    public mutating func remove(_ window: WindowID) {
        order.removeAll { $0 == window }
    }

    public mutating func relabel(_ mapping: [WindowID: WindowID]) {
        order = order.map { mapping[$0] ?? $0 }
    }

    // MARK: Geometry

    /// The columns and rows whose windows have the shape closest to that of the area. A tie goes to fewer empty cells, then
    /// to more columns on a wide area and more rows on a tall one.
    public static func shape(windows n: Int, in area: CGRect, gaps: Gaps) -> (columns: Int, rows: Int) {
        var best: (columns: Int, rows: Int, score: Double, empty: Int)?
        for columns in 1...max(n, 1) {
            let rows = (max(n, 1) + columns - 1) / columns
            let cell = gaps.tile(CGRect(x: 0, y: 0, width: area.width / CGFloat(columns), height: area.height / CGFloat(rows)))
            guard area.width > 0, area.height > 0, !cell.isNull, cell.width > 0, cell.height > 0 else { continue }
            let score = Double(abs(log((cell.width / cell.height) / (area.width / area.height))))
            let empty = columns * rows - n
            if let best {
                let tied = abs(score - best.score) <= 1e-9
                // The columns only grow, so on a wide area a later tie wins.
                guard tied ? empty < best.empty || (empty == best.empty && area.width >= area.height) : score < best.score else { continue }
            }
            best = (columns, rows, score, empty)
        }
        return best.map { ($0.columns, $0.rows) } ?? (1, max(n, 1))
    }

    /// The cell of every window, row by row. All cells have the same size.
    public static func cells(windows n: Int, columns: Int, rows: Int, in area: CGRect) -> [CGRect] {
        let width = area.width / CGFloat(columns), height = area.height / CGFloat(rows)
        return (0..<n).map { index in
            let row = index / columns
            let inRow = min(columns, n - row * columns)
            let x = area.minX + (area.width - CGFloat(inRow) * width) / 2 + CGFloat(index % columns) * width
            return CGRect(x: x, y: area.minY + CGFloat(row) * height, width: width, height: height)
        }
    }

    public mutating func frames(in context: LayoutContext, focused: WindowID?) -> [WindowID: CGRect] {
        guard !order.isEmpty else { return [:] }
        let area = context.gaps.tilingArea(context.viewport)
        let shape = Self.shape(windows: order.count, in: area, gaps: context.gaps)
        let cells = Self.cells(windows: order.count, columns: shape.columns, rows: shape.rows, in: area)
        return Dictionary(zip(order, cells.map(context.gaps.tile)), uniquingKeysWith: { first, _ in first })
    }

    // MARK: Commands

    public mutating func perform(_ command: LayoutCommand, focused: WindowID?, in context: LayoutContext) -> Bool {
        guard command.isFinite else { return false }
        switch command {
        case .move(let direction):
            guard let focused, let index = order.firstIndex(of: focused),
                  let other = neighbor(of: focused, direction, wrap: false, in: context),
                  let target = order.firstIndex(of: other) else { return false }
            order.swapAt(index, target)
            return true

        case .rotate(let clockwise):
            guard order.count > 1 else { return false }
            if clockwise { order.insert(order.removeLast(), at: 0) } else { order.append(order.removeFirst()) }
            return true

        default:
            return false
        }
    }
}
