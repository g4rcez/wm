import Foundation

/// A window is read for the first time while its app is still drawing it, and its title may not be the final one: a browser
/// window shows a bare address or the name of the app for a moment, and a picture-in-picture window starts with no title. A rule
/// that looks at the title would float a normal window for good, or tile a popup for good, on that first title.
/// So for the first seconds the rules are matched again whenever the title changes. The window is changed only if nobody else
/// did: a window whose float state is no longer the one it opened with was floated or tiled by the user, a command or a script.
public enum OpeningRuleCheck {
    /// How long after a window opens that its title is allowed to change the rule that applies, in seconds.
    public static let window: TimeInterval = 2

    /// The float state the window should have now, or `nil` to leave it as it is.
    /// - `opened`: whether the window floated when it opened.
    /// - `now`: whether the rules float it, matched on the title it has now.
    /// - `current`: whether it floats at this moment.
    /// - `elapsed`: seconds since it opened.
    public static func revisedFloat(opened: Bool, now: Bool, current: Bool, elapsed: TimeInterval) -> Bool? {
        guard elapsed <= window, opened != now, current == opened else { return nil }
        return now
    }
}
