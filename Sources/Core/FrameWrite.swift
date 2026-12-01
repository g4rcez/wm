import CoreGraphics

/// One Accessibility write of a window frame. Each one costs the app a layout, so a frame uses as few as it can.
public enum FrameWrite: Sendable, Equatable {
    case size, position

    /// How long (in seconds) an app may still be drawing a move after the write that started it. Apps take about 0.25 s.
    public static let glideTime = 0.45

    /// The writes that make the app draw the move from `old` to `new` itself: `jump` lands at once, then the app glides the
    /// window through `glide`. An app draws one of the two at a time, and a later write of the other one stops it half way, so
    /// when both change one jumps first: the position of a window that grows (at its old place the screen could clamp the new
    /// size), the size of one that shrinks (it then slides to its place). `nil`: nothing changes.
    public static func glide(from old: CGRect, to new: CGRect) -> (jump: [FrameWrite], glide: FrameWrite)? {
        if old == new { return nil }
        if old.size == new.size { return ([], .position) }
        if old.origin == new.origin { return ([], .size) }
        if new.width <= old.width && new.height <= old.height { return ([.size], .position) }
        return ([.position], .size)
    }

    /// The writes that take a window of size `old` (`nil`: unknown) to a frame of size `new`. Some apps clamp a size change
    /// against the old position (AeroSpace #143): a window that grows moves first, one that shrinks is resized first, and
    /// when neither is sure the size is written before and after the position.
    public static func order(from old: CGSize?, to new: CGSize) -> [FrameWrite] {
        guard let old else { return [.size, .position, .size] }
        if old == new { return [.position] }
        if new.width >= old.width && new.height >= old.height { return [.position, .size] }
        if new.width <= old.width && new.height <= old.height { return [.size, .position] }
        return [.size, .position, .size]
    }
}
