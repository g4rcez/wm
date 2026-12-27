import CoreGraphics
import Foundation

/// The workspace where a window opens: the first of these that is known. `host` is the terminal that the window swallows and
/// `sameWindow` where this very window was. `asked` is what the user asked for this one start of the app (`exec --workspace`, the
/// overview), so it wins over `reopened`, the guess for an app that came back, and over what holds for every start:
/// `remembered` and `rule`. `place` is where macOS put it.
public func openingWorkspace(
    host: String?, sameWindow: String?, asked: String?, reopened: String?, remembered: String?, rule: String?, place: String?
) -> String {
    host ?? sameWindow ?? asked ?? reopened ?? remembered ?? rule ?? place ?? "1"
}

/// Where the windows of an app were when the app quit, for a while. An app that comes back (an update, a crash, a quit and an
/// open) restores its windows as new windows, with new ids: without this they would open on the workspace that shows then,
/// which looks like wm moved them. A window of the same app that opens again takes the place of the closed one with its title,
/// else the first closed one; it keeps the workspace of that one, and its floating state only when the title is the same.
///
/// Only a window from a new process of the app counts: a window that the same process opens (Cmd-N after closing a document)
/// is a new window, and opens where the user is.
///
/// One thing is the exception: a window id is never used twice, so the same id from the same process is the same window. An
/// app can leave a window out of its Accessibility list for a while and list it again: it goes back where it was.
public struct RecentlyClosed: Sendable {
    public struct Place: Sendable, Equatable {
        public var id: WindowID
        public var bundleID: String
        public var pid: pid_t
        public var title: String
        public var workspace: String
        public var floating: Bool
        public var floatFrame: CGRect?

        public init(
            bundleID: String, pid: pid_t, title: String, workspace: String, floating: Bool, floatFrame: CGRect?, id: WindowID = 0
        ) {
            self.id = id
            self.bundleID = bundleID
            self.pid = pid
            self.title = title
            self.workspace = workspace
            self.floating = floating
            self.floatFrame = floatFrame
        }
    }

    /// How long a place waits for its app to come back, in seconds: an update can take minutes.
    public static let keep: TimeInterval = 300

    /// How long a place waits for its own window to be listed again, in seconds. The id says it is the same window, so this
    /// can be long: it only bounds the memory.
    public static let keepSameWindow: TimeInterval = 3600

    private var places: [(place: Place, closed: TimeInterval, order: Int)] = []
    private var counter = 0

    public init() {}

    public mutating func add(_ place: Place, now: TimeInterval) {
        prune(now)
        counter += 1
        places.append((place, now, counter))
    }

    /// The place of the window `id` of process `pid` when it was forgotten, and that place is used up.
    public mutating func takeSame(id: WindowID, pid: pid_t, now: TimeInterval) -> Place? {
        prune(now)
        guard id != 0, let index = places.lastIndex(where: { $0.place.id == id && $0.place.pid == pid }) else { return nil }
        return places.remove(at: index).place
    }

    /// The place of a closed window that a new window of `bundleID` from process `pid` takes, and that place is used up.
    public mutating func take(bundleID: String, pid: pid_t, title: String, now: TimeInterval) -> Place? {
        takeMatch(bundleID: bundleID, pid: pid, title: title, now: now)?.place
    }

    /// A place that a new window takes, and whether the closed window had the same title. Without the title the pair is only
    /// "a window of the same app": the workspace is a good guess, but its floating state and its frame belong to that closed
    /// window (a popup, say), not to this one.
    public struct Match: Sendable, Equatable {
        public var place: Place
        public var sameTitle: Bool
    }

    public mutating func takeMatch(bundleID: String, pid: pid_t, title: String, now: TimeInterval) -> Match? {
        prune(now)
        let candidates = places.enumerated().compactMap { index, entry -> RestoreCandidate? in
            guard entry.place.bundleID == bundleID, entry.place.pid != pid, now - entry.closed <= Self.keep else { return nil }
            return RestoreCandidate(key: index, bundleID: bundleID, title: entry.place.title, order: entry.order)
        }
        guard let best = bestRestoreMatch(bundleID: bundleID, title: title, among: candidates) else { return nil }
        let sameTitle = !title.isEmpty && best.title == title
        return Match(place: places.remove(at: best.key).place, sameTitle: sameTitle)
    }

    private mutating func prune(_ now: TimeInterval) {
        places.removeAll { now - $0.closed > Self.keepSameWindow }
    }
}
