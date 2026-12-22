import CoreGraphics

/// The grey levels of a picture, to find where the ink of a word is.
struct InkMap {
    /// A pixel this far from the background, of 255, is ink.
    private static let contrast = 24

    private let pixels: [UInt8]
    private let width: Int
    private let height: Int

    init?(_ image: CGImage) {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height)
        let size = CGRect(x: 0, y: 0, width: width, height: height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: size)
            return true
        }
        guard drawn else { return nil }
        self.pixels = pixels
        self.width = width
        self.height = height
    }

    /// The box without the blank columns at its left and right. `box` is as Vision gives it: 0 to 1, origin at the bottom
    /// left. A box with no ink, or with nothing that stands out, stays as it is.
    func trimmed(_ box: CGRect) -> CGRect {
        let columns = max(Int(box.minX * CGFloat(width)), 0)..<min(Int((box.maxX * CGFloat(width)).rounded(.up)), width)
        // The top and bottom of the box can touch the lines around it.
        let rows = max(Int((1 - box.maxY + box.height * 0.1) * CGFloat(height)), 0)
            ..< min(Int((1 - box.minY - box.height * 0.1) * CGFloat(height)), height)
        guard !columns.isEmpty, !rows.isEmpty else { return box }
        var levels = [Int](repeating: 0, count: 256)
        for row in rows {
            for column in columns { levels[Int(pixels[row * width + column])] += 1 }
        }
        let background = levels.indices.max { levels[$0] < levels[$1] }!
        func hasInk(_ column: Int) -> Bool {
            rows.contains { abs(Int(pixels[$0 * width + column]) - background) > Self.contrast }
        }
        guard var first = columns.first(where: hasInk), let last = columns.last(where: hasInk) else { return box }
        // Ink on the left edge, then a gap as wide as a space, is the end of the word before: the word starts after the gap.
        if first == columns.lowerBound, let end = columns.first(where: { !hasInk($0) }),
           let next = columns[end...].first(where: hasInk), next - end >= rows.count / 2 {
            first = next
        }
        return CGRect(
            x: CGFloat(first) / CGFloat(width), y: box.minY, width: CGFloat(last + 1 - first) / CGFloat(width), height: box.height)
    }
}
