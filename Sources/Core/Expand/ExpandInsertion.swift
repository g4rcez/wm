import Foundation

/// How a text goes in the app.
public struct ExpandInsertion: Sendable, Equatable {
    public var text: String
    /// How many characters the cursor goes back when the text is in.
    public var back: Int
    /// Paste it, or type it.
    public var pastes: Bool

    /// `separator` ended the trigger and goes after the text. `backend` is that of the match, which wins over the one of the options.
    public init(_ raw: String, separator: String = "", backend: ExpandBackend? = nil, options: ExpandOptions = ExpandOptions()) {
        let text = raw.replacing("\r\n", with: "\n")
        let hasLines = text.contains("\n")
        (self.text, back) = ExpandTemplate.cursor(in: text + separator)
        pastes = switch backend ?? options.backend {
        case .auto: self.text.count > options.clipboardThreshold || hasLines
        case .inject: false
        case .clipboard: true
        }
    }
}

/// The places in `names` that `query` finds, the best first. An empty query finds all of them, in their order.
public func expandSearch(_ query: String, in names: [String]) -> [Int] {
    names.enumerated().compactMap { index, name in fuzzyScore(query, name).map { (index: index, score: $0) } }
        .sorted { ($1.score, $0.index) < ($0.score, $1.index) }.map(\.index)
}
