import AppKit
import CoreText

/// The widths of a text set in the system font. The font on the screen is not known, but the shares of the letters in a word
/// are close enough, and much closer than equal parts.
enum TextMetrics {
    /// The size of the text of a control.
    static let controlSize: CGFloat = 13
    static let longestWord = 200

    /// The size of a font whose line is `height` high.
    static func size(lineHeight height: CGFloat) -> CGFloat { max(height / 1.2, 1) }

    static func width(of text: String, size: CGFloat = controlSize) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, size: size), nil, nil, nil))
    }

    /// Where each character starts and the last one ends, as shares of the width: see `TextWord.edges`. `nil` for a text that
    /// does not go from left to right.
    static func fractions(of text: String) -> [CGFloat]? {
        // A longer run of characters with no space goes over lines, where the widths say nothing and take long to find.
        guard text.utf16.count <= longestWord, let share = shares(of: text) else { return nil }
        var offset = 0
        var fractions = [share(0)]
        for character in text {
            offset += character.utf16.count
            let next = share(offset)
            guard next >= fractions[fractions.count - 1] else { return nil }
            fractions.append(next)
        }
        return fractions
    }

    /// The share of the width of `text` that is before a UTF-16 offset. The text is laid out once, however often it is asked.
    static func shares(of text: String) -> ((Int) -> CGFloat)? {
        let line = line(text, size: controlSize)
        let total = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        guard total > 0 else { return nil }
        return { min(max(CTLineGetOffsetForStringIndex(line, $0, nil) / total, 0), 1) }
    }

    private static func line(_ text: String, size: CGFloat) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size)]))
    }
}
