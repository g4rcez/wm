/// A window that is sent to an empty workspace arrives maximized: it is alone, so it fills the work area. That is not a choice
/// of the user, and it must end when a second window joins, or the first one covers every window that opens later and the
/// workspace looks as if it lost its tiling. A maximize that the user asks for (`window maximize`) is a choice: it stays.
///
/// Whether the maximize of `window` that came with its arrival is over. It is over when the user ended it, when the window left
/// the layout (it moved away or floats), or when another window is tiled next to it.
public func arrivalMaximizeEnds(window: WindowID, tiled: [WindowID], maximized: Set<WindowID>) -> Bool {
    !maximized.contains(window) || !tiled.contains(window) || tiled.contains { $0 != window }
}

/// The window whose maximize is an arrival, for a workspace that a saved state brings back.
///
/// A state saved before wm marked the arrivals (`saved` is `nil`) has no mark. A workspace whose only tiled window is maximized
/// is taken as an arrival: it is the state that a window sent to an empty workspace is in, and one that the user chose looks the
/// same until a second window joins, which is when the bug shows. A state with the mark says what it is.
public func restoredArrival(saved: [WindowID]?, maximized: Set<WindowID>, tiled: Set<WindowID>) -> WindowID? {
    if let saved { return saved.first { maximized.contains($0) && tiled.contains($0) } }
    guard tiled.count == 1, let only = tiled.first, maximized == [only] else { return nil }
    return only
}
