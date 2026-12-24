import ApplicationServices

/// The notifications of an app that wm still has to ask for. An app that has just started does not answer yet
/// (`kAXErrorCannotComplete`). Without a second try, wm would never hear of its windows.
struct ObserverRegistration {
    private(set) var missing: [String]
    private var tries = 0
    /// About a minute: a large app can take that long to start.
    private static let maxTries = 60

    init(_ names: [String]) { missing = names }

    /// Asks for what is missing. Returns the seconds to wait before the next call, or `nil` when there is nothing left to try.
    mutating func attempt(_ add: (String) -> AXError) -> Double? {
        missing = missing.filter { name in
            switch add(name) {
            // The last two stay as they are, however often wm asks.
            case .success, .notificationAlreadyRegistered, .notificationUnsupported, .notImplemented: false
            default: true
            }
        }
        tries += 1
        guard !missing.isEmpty, tries < Self.maxTries else { return nil }
        return min(0.1 * Double(tries), 1)
    }
}
