/// Whether wm has stopped tiling: the user paused it (`wm pause`), or it paused itself because only the built-in display of
/// a laptop is connected (`pause_on_builtin_display`).
///
/// The rules: a pause of the user stays until the user resumes, whatever the displays do. The pause for the built-in display
/// follows the displays, and `wm resume` ends it until an external display has come and gone again, so that a reload of the
/// config does not pause wm again.
public struct TilingPause: Equatable, Sendable {
    public private(set) var manual = false
    public private(set) var auto = false
    /// The user resumed while only the built-in display was connected.
    private var suppressed = false

    public init() {}

    public var isPaused: Bool { manual || auto }

    public mutating func pause() { manual = true }

    public mutating func resume() {
        manual = false
        if auto { suppressed = true }
        auto = false
    }

    /// Call when the displays change, and when the config loads. `onlyBuiltin` is `true` when every display is the built-in one.
    public mutating func displays(onlyBuiltin: Bool, enabled: Bool) {
        if !onlyBuiltin { suppressed = false }
        auto = enabled && onlyBuiltin && !suppressed
    }
}
