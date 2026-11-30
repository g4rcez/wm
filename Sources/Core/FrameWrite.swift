import CoreGraphics

/// One Accessibility write of a window frame. Each one costs the app a layout, so a frame uses as few as it can.
public enum FrameWrite: Sendable, Equatable {
    case size, position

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
