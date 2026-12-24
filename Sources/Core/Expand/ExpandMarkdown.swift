import Foundation

/// The HTML of a Markdown text, to paste it as rich text. The parser is the one of Foundation.
public enum ExpandMarkdown {
    public static func html(_ markdown: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let text = try? AttributedString(markdown: markdown, options: options) else { return escape(markdown) }
        var out = ""
        var open: [PresentationIntent.IntentType] = []
        func close(to count: Int) {
            while open.count > count { out += tags(open.removeLast()).close }
        }
        for run in text.runs {
            // From the outer block to the inner one.
            let blocks = Array((run.presentationIntent?.components ?? []).reversed())
            close(to: zip(open, blocks).prefix { $0.identity == $1.identity }.count)
            for block in blocks[open.count...] {
                out += tags(block).open
                open.append(block)
            }
            out += inline(run, String(text[run.range].characters))
        }
        close(to: 0)
        // One paragraph goes in the line of the cursor.
        if out.hasPrefix("<p>"), out.hasSuffix("</p>"), out.ranges(of: "<p>").count == 1 { return String(out.dropFirst(3).dropLast(4)) }
        return out
    }

    private static func tags(_ block: PresentationIntent.IntentType) -> (open: String, close: String) {
        func pair(_ tag: String) -> (String, String) { ("<\(tag)>", "</\(tag)>") }
        return switch block.kind {
        case .paragraph: pair("p")
        case .header(let level): pair("h\(level)")
        case .orderedList: pair("ol")
        case .unorderedList: pair("ul")
        case .listItem: pair("li")
        case .blockQuote: pair("blockquote")
        case .codeBlock: ("<pre><code>", "</code></pre>")
        case .thematicBreak: ("<hr>", "")
        case .table: pair("table")
        case .tableHeaderRow, .tableRow: pair("tr")
        case .tableCell: pair("td")
        @unknown default: ("", "")
        }
    }

    private static func inline(_ run: AttributedString.Runs.Run, _ text: String) -> String {
        if run.presentationIntent?.components.contains(where: { $0.kind == .thematicBreak }) == true { return "" }
        let intent = run.inlinePresentationIntent ?? []
        if intent.contains(.lineBreak) { return "<br>" }
        if intent.contains(.softBreak) { return " " }
        var out = escape(text)
        for (kind, tag) in [(InlinePresentationIntent.code, "code"), (.emphasized, "em"), (.stronglyEmphasized, "strong"), (.strikethrough, "del")]
        where intent.contains(kind) { out = "<\(tag)>\(out)</\(tag)>" }
        if let link = run.link { out = "<a href=\"\(escape(link.absoluteString))\">\(out)</a>" }
        return out
    }

    private static func escape(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
    }
}
