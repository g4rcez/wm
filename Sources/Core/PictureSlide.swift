import CoreGraphics

/// What a slide of window pictures shows on one screen (`animations.windows.pictures`). The windows move once, under the
/// pictures, and the pictures slide.
public enum PictureSlide {
    public struct Move: Sendable, Equatable {
        public let from: CGRect
        public let to: CGRect
        public init(from: CGRect, to: CGRect) {
            self.from = from
            self.to = to
        }
    }

    /// The windows that show in `area` at the start or at the end of a change from `from` to `to`, moving or not. A window with
    /// no frame on one of the two sides is not one of them.
    public static func shown(from: [WindowID: CGRect], to: [WindowID: CGRect], in area: CGRect) -> [WindowID: Move] {
        var result: [WindowID: Move] = [:]
        for (id, end) in to {
            guard let start = from[id], start.intersects(area) || end.intersects(area) else { continue }
            result[id] = Move(from: start, to: end)
        }
        return result
    }

    /// Where the picture of a window comes from when a slide starts.
    public enum Source: Sendable, Equatable {
        /// The whole window is on a screen: a fast picture of it.
        case screen
        /// It is not, and there is an earlier picture of this shape: that one, with a fresh picture of the part that shows
        /// (`visible`, `nil` when no part or parts on two screens show) on top.
        case earlier(visible: CGRect?)
        /// A full capture, which takes longer.
        case capture
    }

    /// `earlier` is the size of the picture that was kept of the window, in pixels.
    public static func source(of frame: CGRect, screens: [CGRect], earlier: CGSize?) -> Source {
        if screens.contains(where: { $0.insetBy(dx: -1, dy: -1).contains(frame) }) { return .screen }
        guard let earlier, fits(earlier, frame.size) else { return .capture }
        let parts = screens.map { $0.intersection(frame) }.filter { !$0.isEmpty }
        return .earlier(visible: parts.count == 1 ? parts[0] : nil)
    }

    /// Whether a picture of `pixels` has the shape of a window or a part of `size` (within 2 %).
    public static func fits(_ pixels: CGSize, _ size: CGSize) -> Bool {
        guard pixels.height > 0, size.width > 0, size.height > 0 else { return false }
        return abs(pixels.width / pixels.height / (size.width / size.height) - 1) < 0.02
    }

    /// Seconds in which a critically damped spring of `rate` arrives: what is left of the way then is 0.05 %.
    public static func duration(rate: Double) -> Double { 10 / rate }
}
