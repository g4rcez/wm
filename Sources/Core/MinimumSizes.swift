import CoreGraphics

/// The smallest size that each window was seen to keep. A tile smaller than that would leave the window sticking out past the
/// edge of the screen, so the window moves inside the screen instead, over its neighbour.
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

    /// A window that is seen smaller than what was learned takes less after all: that side is forgotten. A slow app, or a
    /// window that the user was resizing, must not be held to a size that it does not need.
    public mutating func observe(_ id: WindowID, actual: CGSize) {
        guard var size = sizes[id] else { return }
        if actual.width < size.width - FrameDrift.tolerance { size.width = 0 }
        if actual.height < size.height - FrameDrift.tolerance { size.height = 0 }
        sizes[id] = size == .zero ? nil : size
    }

    /// The frame to send to a window whose tile is `target`: the size of the tile, at a place where the window is inside
    /// `area` even when it keeps its own size. The app is always asked for the tile, so it can take it. A tile that is not
    /// inside `area` is off the screen on purpose (a scrolled lane) and stays as it is.
    public func fitted(_ id: WindowID, target: CGRect, area: CGRect) -> CGRect {
        guard let minimum = sizes[id], area.insetBy(dx: -1, dy: -1).contains(target) else { return target }
        var kept = target
        kept.size.width = max(kept.width, minimum.width)
        kept.size.height = max(kept.height, minimum.height)
        guard kept != target else { return target }
        return CGRect(origin: FloatGeometry.fitted(kept, in: area).origin, size: target.size)
    }

    public mutating func forget(_ id: WindowID) { sizes[id] = nil }
}
