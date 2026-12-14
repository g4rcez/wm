import AppKit
import Testing
@testable import Platform

struct TextRecognizerTests {
    private static let size = CGSize(width: 900, height: 80)
    private static let margin: CGFloat = 20

    /// Light text on black, as a terminal shows it, and the place where each word starts.
    private func picture(of text: String) throws -> (image: CGImage, starts: [CGFloat]) {
        let context = try #require(CGContext(
            data: nil, width: Int(Self.size.width), height: Int(Self.size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: Self.size))
        let font = NSFont.monospacedSystemFont(ofSize: 26, weight: .regular)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white]))
        context.textPosition = CGPoint(x: Self.margin, y: 30)
        CTLineDraw(line, context)
        let characters = Array(text)
        let starts = characters.indices.filter { characters[$0] != " " && ($0 == 0 || characters[$0 - 1] == " ") }
            .map { Self.margin + CTLineGetOffsetForStringIndex(line, $0, nil) }
        return (try #require(context.makeImage()), starts)
    }

    @Test(arguments: ["alpha beta gamma", "open the file with kitty"])
    func aWordStartsAtItsFirstLetter(text: String) async throws {
        let (image, starts) = try picture(of: text)
        let display = CGRect(origin: .zero, size: Self.size)
        let words = await TextRecognizer.words(in: image, display: display, windows: [(0, display)]).sorted { $0.frame.minX < $1.frame.minX }
        #expect(words.map(\.text) == text.split(separator: " ").map(String.init))
        for (word, start) in zip(words, starts) {
            // A letter has a little room at its left, which is not ink.
            #expect(abs(word.frame.minX - start) < 4, "\(word.text) starts at \(word.frame.minX), its letter at \(start)")
        }
    }
}
