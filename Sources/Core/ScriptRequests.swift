import CoreGraphics
import Foundation

/// What came back for a `ScriptRequest`.
public enum ScriptAnswer: Equatable, Sendable {
    /// One cell for each window, as fractions of the screen.
    case cells([CGRect])
    case failed(String)
    /// The config that defined the function was loaded again before it ran: nothing to tell the user.
    case replaced
}

/// When a workspace asks the function of its `wm.layout`, and what an answer means. The main thread never waits for Lua: it asks,
/// goes on, and gets the answer later. The app only carries the requests and the answers; the decisions are here.
public struct ScriptRequests: Sendable {
    /// How long the windows keep their places when there are no cells for their number yet. After it they show as a grid.
    public static let patience: TimeInterval = 0.2

    private struct Space: Sendable {
        /// The request that Lua has now. There is one at a time.
        var asked: (id: Int, request: ScriptRequest)?
        /// The request that the function failed on: asking the same again would fail again.
        var failed: ScriptRequest?
        /// Since when the windows wait for the answer to `asked`, without cells that fit their number.
        var waitingSince: TimeInterval?
    }

    private var spaces: [String: Space] = [:]
    private var lastID = 0
    /// The layouts whose failure the user knows of.
    private var reported: Set<String> = []

    public init() {}

    /// An id when Lua must be asked now, or `nil`: the cells answer this request already, the function failed on it, or an earlier
    /// request is still on its way (the app comes back here after that answer). `answered` is the request of the cells in use.
    public mutating func ask(_ request: ScriptRequest, answered: ScriptRequest?, in workspace: String) -> Int? {
        let space = spaces[workspace] ?? Space()
        guard request.count > 0, space.asked == nil, request != answered, request != space.failed else { return nil }
        lastID += 1
        spaces[workspace, default: space].asked = (lastID, request)
        return lastID
    }

    /// How much longer the windows of the workspace keep the places they have, or `nil` when the layout places them. Call it after
    /// `ask`. `hasCells`: the layout has cells for the number of windows.
    public mutating func wait(in workspace: String, hasCells: Bool, now: TimeInterval) -> TimeInterval? {
        guard !hasCells, let space = spaces[workspace], space.asked != nil else {
            spaces[workspace]?.waitingSince = nil
            return nil
        }
        let since = space.waitingSince ?? now
        spaces[workspace]?.waitingSince = since
        let left = since + Self.patience - now
        return left > 0 ? left : nil
    }

    public struct Result: Equatable, Sendable {
        public var request: ScriptRequest
        /// The cells for the layout to take, or `nil` when the function failed.
        public var cells: [CGRect]?
        /// What to tell the user: the first failure of a layout, until it works again or the config is loaded again.
        public var problem: String?
    }

    /// The answer to the request `id`. `nil` for an answer that nothing waits for.
    public mutating func receive(_ answer: ScriptAnswer, id: Int, in workspace: String) -> Result? {
        guard let asked = spaces[workspace]?.asked, asked.id == id else { return nil }
        spaces[workspace]?.asked = nil
        spaces[workspace]?.waitingSince = nil
        switch answer {
        case .cells(let cells):
            spaces[workspace]?.failed = nil
            reported.remove(asked.request.name)
            return Result(request: asked.request, cells: cells)
        case .failed(let message):
            spaces[workspace]?.failed = asked.request
            return Result(request: asked.request, problem: reported.insert(asked.request.name).inserted ? message : nil)
        case .replaced:
            return nil
        }
    }

    /// The config was loaded again: its functions are new. An answer to an old request is not used, because its id is gone.
    public mutating func reset() {
        spaces = [:]
        reported = []
    }
}
