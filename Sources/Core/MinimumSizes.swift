import CoreGraphics

/// The smallest size that each window was seen to keep. A tile smaller than that would leave the window sticking out past the
/// edge of the screen, so the window gets the size it takes and moves inside the screen instead, over its neighbour.
public struct MinimumSizes: Sendable {
    private var sizes: [WindowID: CGSize] = [:]

    public init() {}

    /// The app kept `actual` although wm sent `sent` again and again: a side that is larger is the smallest that it takes.
    /// `true` when that is news.
    public mutating func record(_ id: WindowID, actual: CGSize, sent: CGSize) -> Bool {
        var size = sizes[id] ?? .zero
        if actual.width > sent.width + FrameDrift.tolerance { size.width = actual.width }
        if actual.height > sent.height + FrameDrift.tolerance { size.height = actual.height }
        guard size != (sizes[id] ?? .zero) else { return false }
        sizes[id] = size
        return true
    }

    /// The frame for a window whose tile is `target`. A tile that is not inside `area` is off the screen on purpose (a
    /// scrolled lane) and stays as it is.
    public func fitted(_ id: WindowID, target: CGRect, area: CGRect) -> CGRect {
        guard let minimum = sizes[id], area.insetBy(dx: -1, dy: -1).contains(target) else { return target }
        var frame = target
        frame.size.width = max(frame.width, minimum.width)
        frame.size.height = max(frame.height, minimum.height)
        return frame == target ? target : FloatGeometry.fitted(frame, in: area)
    }

    public mutating func forget(_ id: WindowID) { sizes[id] = nil }
}
