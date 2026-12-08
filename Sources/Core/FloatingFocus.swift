/// Where `focus left|right|up|down` goes when the floating windows of a workspace are part of the focus order. The order is the
/// tiled windows of the layout, then the floating ones: a floating window is always at the end. `right` and `down` go forward in
/// it, `left` and `up` go back.
public enum FloatingFocus {
    private static func isForward(_ direction: Direction) -> Bool { direction == .right || direction == .down }

    /// The floating window that gets the focus when a tiled window has no neighbor in `direction`. Going forward past the last
    /// tiled window enters the first floating one. Going back past the first tiled window goes around to the last floating one
    /// with `wrap`, and nowhere without it.
    public static func pastTiledEdge(_ direction: Direction, floating: [WindowID], wrap: Bool) -> WindowID? {
        if isForward(direction) { return floating.first }
        return wrap ? floating.last : nil
    }

    /// The window that gets the focus from the floating window `id`. Going back from the first floating window returns to the
    /// last tiled one. Going forward from the last one, or back with no tiled window, goes around only with `wrap`.
    public static func next(
        from id: WindowID, _ direction: Direction, tiled: [WindowID], floating: [WindowID], wrap: Bool
    ) -> WindowID? {
        guard let index = floating.firstIndex(of: id) else { return nil }
        let target: WindowID?
        if isForward(direction) {
            target = floating.indices.contains(index + 1) ? floating[index + 1] : (wrap ? tiled.first ?? floating.first : nil)
        } else {
            target = index > 0 ? floating[index - 1] : (tiled.last ?? (wrap ? floating.last : nil))
        }
        return target == id ? nil : target
    }
}
