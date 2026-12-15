/// What to do with the event taps, decided from the outside of the thread that serves them. An active tap holds every key and click
/// of the Mac until its process answers, so a process that is stuck, or that macOS no longer trusts, freezes the input of the whole
/// Mac. The main thread cannot judge itself, so a thread of its own does, with this rule.
public enum TapWatchdog: Equatable, Sendable {
    /// Turn the taps off: the input goes to the apps again.
    case suspend
    /// The taps were off and the main thread answers again, with the permission: turn them on.
    case resume
    case keep

    /// How long the main thread may stay silent, in seconds, before the taps go off.
    public static let silenceLimit: Double = 2

    /// `secondsSinceBeat` is the time since the main thread last answered, `trusted` whether the process still has the Accessibility
    /// permission, `suspended` whether the watchdog has switched the taps off.
    public static func action(secondsSinceBeat: Double, trusted: Bool, suspended: Bool) -> TapWatchdog {
        let healthy = trusted && secondsSinceBeat <= silenceLimit
        switch (healthy, suspended) {
        case (false, false): return .suspend
        case (true, true): return .resume
        default: return .keep
        }
    }
}
