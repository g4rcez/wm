import CoreGraphics
import Foundation

/// What the function of a `wm.layout` is asked. It is the `ctx` of the function, so the same request has the same answer.
public struct ScriptRequest: Equatable, Sendable {
    /// The name of the layout.
    public var name: String
    /// How many windows need a cell.
    public var count: Int
    /// The size of the screen without the outer gaps, in points.
    public var width: Double
    public var height: Double
    /// The place of the focused window, from 1. `nil` when the focus is not on a window of the layout.
    public var focused: Int?
    public var mainCount: Int
    public var mainRatio: Double

    public init(name: String, count: Int, width: Double, height: Double, focused: Int?, mainCount: Int, mainRatio: Double) {
        self.name = name
        self.count = count
        self.width = width
        self.height = height
        self.focused = focused
        self.mainCount = mainCount
        self.mainRatio = mainRatio
    }
}

/// A layout that `wm.layout` in init.lua defines. The engine never runs Lua: it places the windows in the last cells that the
/// function gave (`take`), and as a grid while there are none for this number of windows.
public struct ScriptEngine: LayoutEngine {
    public let name: String
    /// The order of the windows, and their places while there are no cells.
    private var grid: GridEngine
    /// The main count and the main ratio, with the limits and the config keys of the master layout. It holds no window.
    private var main: MasterEngine
    /// The cell of each window, as fractions of the screen.
    private var cells: [CGRect] = []
    /// The request that the cells answer. `nil` for the cells of a saved state, so that the function is asked again.
    public private(set) var answered: ScriptRequest?

    /// For the protocol: an engine with no name, whose windows stay a grid.
    public init(settings: Settings) { self.init(name: "", settings: settings) }

    public init(name: String, settings: Settings) {
        self.name = name
        grid = GridEngine(settings: settings)
        main = MasterEngine(settings: settings)
    }

    /// The order, the live values and the last cells, for saving. With the cells, a restart shows the windows where they were.
    public struct State: Codable, Sendable {
        public fileprivate(set) var name: String
        fileprivate var order: [WindowID]
        fileprivate var main: MasterEngine.State
        fileprivate var cells: [CGRect]?
    }

    public init(settings: Settings, state: State) {
        self.init(name: state.name, settings: settings)
        for window in state.order { grid.insert(window, after: nil) }
        main = MasterEngine(settings: settings, state: state.main)
        // A damaged file must not put a window out of sight.
        let saved = state.cells ?? []
        cells = saved.allSatisfy(Self.isCell) ? saved : []
    }

    public var state: LayoutState {
        .script(State(name: name, order: windows, main: main.savedState, cells: cells.isEmpty ? nil : cells))
    }

    public var windows: [WindowID] { grid.windows }

    public func templateError(_ template: SplitTemplate, focused: WindowID?) -> String? {
        grid.templateError(template, focused: focused)
    }

    public mutating func insert(_ window: WindowID, after anchor: WindowID?) { grid.insert(window, after: anchor) }

    public mutating func remove(_ window: WindowID) { grid.remove(window) }

    public mutating func relabel(_ mapping: [WindowID: WindowID]) { grid.relabel(mapping) }

    // MARK: Cells

    /// The smallest width and height of a cell.
    public static let minimumCell = 0.01

    private static func isCell(_ cell: CGRect) -> Bool {
        cell.isFinite && SplitTemplate.unit.insetBy(dx: -0.001, dy: -0.001).contains(cell) && cell.width >= minimumCell && cell.height >= minimumCell
    }

    /// Whether the last cells fit the number of windows.
    public var hasCells: Bool { cells.count == windows.count }

    /// What the function has to answer for the windows as they are now.
    public func request(in context: LayoutContext, focused: WindowID?) -> ScriptRequest {
        let area = context.gaps.outerArea(context.viewport)
        return ScriptRequest(
            name: name, count: windows.count, width: area.width, height: area.height,
            focused: focused.flatMap { windows.firstIndex(of: $0) }.map { $0 + 1 }, mainCount: main.count, mainRatio: main.ratio)
    }

    /// Takes the cells that the function gave for `request`, unless they are of another layout or another number of windows.
    /// Returns `true` when a window has another place now.
    public mutating func take(_ new: [CGRect], for request: ScriptRequest) -> Bool {
        guard request.name == name, new.count == windows.count else { return false }
        answered = request
        guard new != cells else { return false }
        cells = new
        return true
    }

    public mutating func frames(in context: LayoutContext, focused: WindowID?) -> [WindowID: CGRect] {
        guard hasCells else { return grid.frames(in: context, focused: focused) }
        let area = context.gaps.tilingArea(context.viewport)
        return Dictionary(zip(windows, cells.map { cell in
            let place = area.scaled(by: cell), tile = context.gaps.tile(place)
            // The gap can be larger than a small cell.
            return tile.isNull ? place : tile
        }), uniquingKeysWith: { first, _ in first })
    }

    // MARK: Commands

    public mutating func perform(_ command: LayoutCommand, focused: WindowID?, in context: LayoutContext) -> Bool {
        switch command {
        case .move(let direction):
            guard let focused, let other = neighbor(of: focused, direction, wrap: false, in: context) else { return false }
            swapTiles(focused, other)
            return true
        case .rotate: return grid.perform(command, focused: focused, in: context)
        case .masterCount, .masterRatio: return main.perform(command, focused: nil, in: context)
        default: return false
        }
    }
}
