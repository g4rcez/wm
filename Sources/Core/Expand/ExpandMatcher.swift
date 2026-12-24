import Foundation

/// What was typed and matched.
public struct ExpandHit: Sendable, Equatable {
    public enum Case: Sendable, Equatable { case asWritten, capitalized, uppercase }

    /// The index of the match in the book.
    public var match: Int
    /// The text to take away: the trigger, with the separator after it.
    public var typed: String
    /// The separator that ended a word: it goes after the replacement.
    public var separator: String
    public var letterCase: Case
    /// The named groups of a regex.
    public var captures: [String: String]

    public init(match: Int, typed: String, separator: String = "", letterCase: Case = .asWritten, captures: [String: String] = [:]) {
        self.match = match
        self.typed = typed
        self.separator = separator
        self.letterCase = letterCase
        self.captures = captures
    }
}

/// Follows what the user types and finds the triggers in it. It keeps the last characters in memory and nothing else.
public struct ExpandMatcher: Sendable {
    private struct Entry: Sendable {
        var match: Int
        var letterCase: ExpandHit.Case
        var leftWord: Bool
        var rightWord: Bool
    }

    private struct Pattern: Sendable {
        var match: Int
        var regex: NSRegularExpression
        var names: [String]
    }

    /// A regex that needs longer is given up: the keyboard waits for the answer.
    private static let regexSeconds = 0.02

    private var entries: [String: [Entry]] = [:]
    /// The lengths of the triggers, the longest first.
    private var lengths: [Int] = []
    private var patterns: [Pattern] = []
    private let separators: Set<Character>
    private let regexBuffer: Int
    private var limit = 0
    private var buffer: [Character] = []

    public var isEmpty: Bool { entries.isEmpty && patterns.isEmpty }

    public init(matches: [ExpandMatch] = [], options: ExpandOptions = ExpandOptions()) {
        separators = options.wordSeparators
        regexBuffer = options.regexBuffer
        for (index, match) in matches.enumerated() {
            for trigger in match.triggers {
                for (text, letterCase) in Self.variants(of: trigger, propagates: match.propagateCase) {
                    entries[text, default: []].append(Entry(match: index, letterCase: letterCase, leftWord: match.leftWord, rightWord: match.rightWord))
                }
            }
            if let source = match.regex, let compiled = try? Self.compile(source) {
                patterns.append(Pattern(match: index, regex: compiled.regex, names: compiled.names))
            }
        }
        lengths = Set(entries.keys.map(\.count)).sorted(by: >)
        limit = max((lengths.first ?? 0) + 2, regexBuffer)
    }

    private static func variants(of trigger: String, propagates: Bool) -> [(String, ExpandHit.Case)] {
        var result: [(String, ExpandHit.Case)] = [(trigger, .asWritten)]
        guard propagates else { return result }
        // `a` typed as `A` is a capital, not shouting.
        for (text, letterCase) in [(trigger.firstCapitalized, ExpandHit.Case.capitalized), (trigger.uppercased(), .uppercase)]
        where !result.contains(where: { $0.0 == text }) { result.append((text, letterCase)) }
        return result
    }

    /// A regex that ends where the text ends. Rust writes a named group as `(?P<name>`, and its names can have `_`, which
    /// `NSRegularExpression` refuses: the groups get names of our own, `g0`, `g1`, in the order of `names`.
    public static func compile(_ source: String) throws -> (regex: NSRegularExpression, names: [String]) {
        var out = "", names: [String] = []
        var rest = source[...]
        while let character = rest.first {
            if character == "\\" {
                out += rest.prefix(2)
                rest = rest.dropFirst(2)
            } else if let head = rest.prefixMatch(of: /\(\?P?<([A-Za-z_]\w*)>/) {
                out += "(?<g\(names.count)>"
                names.append(String(head.1))
                rest = rest[head.range.upperBound...]
            } else {
                out.append(character)
                rest = rest.dropFirst()
            }
        }
        return (try NSRegularExpression(pattern: "(?:\(out))\\z"), names)
    }

    public mutating func reset() { buffer = [] }

    public mutating func backspace() { _ = buffer.popLast() }

    /// Adds a typed character. Returns the matches that end with it: more than one when they have the same trigger. `isActive` says
    /// whether a match works in the app in front; it is asked only for a trigger that was typed.
    public mutating func type(_ character: Character, isActive: (Int) -> Bool = { _ in true }) -> [ExpandHit] {
        buffer.append(character)
        if buffer.count > limit { buffer.removeFirst(buffer.count - limit) }
        let hits = triggerHits(isActive) ?? regexHits(isActive)
        if !hits.isEmpty { buffer = [] }
        return hits
    }

    private func triggerHits(_ isActive: (Int) -> Bool) -> [ExpandHit]? {
        let separator = buffer.last.flatMap { separators.contains($0) ? $0 : nil }
        for length in lengths {
            for (atWordEnd, end) in [(false, buffer.count), (true, buffer.count - 1)] where !atWordEnd || separator != nil {
                let start = end - length
                guard start >= 0, let found = entries[String(buffer[start..<end])] else { continue }
                let isWordStart = start == 0 || separators.contains(buffer[start - 1])
                let hits = found.filter { $0.rightWord == atWordEnd && (!$0.leftWord || isWordStart) && isActive($0.match) }
                guard !hits.isEmpty else { continue }
                return hits.map {
                    ExpandHit(match: $0.match, typed: String(buffer[start...]), separator: atWordEnd ? String(separator!) : "",
                              letterCase: $0.letterCase, captures: [:])
                }
            }
        }
        return nil
    }

    private func regexHits(_ isActive: (Int) -> Bool) -> [ExpandHit] {
        guard !patterns.isEmpty else { return [] }
        let text = String(buffer.suffix(regexBuffer))
        let deadline = ProcessInfo.processInfo.systemUptime + Self.regexSeconds
        for pattern in patterns {
            var found: NSTextCheckingResult?
            pattern.regex.enumerateMatches(in: text, options: .reportProgress, range: NSRange(text.startIndex..., in: text)) { result, _, stop in
                found = result
                if result != nil || ProcessInfo.processInfo.systemUptime > deadline { stop.pointee = true }
            }
            guard let found, found.range.length > 0, let range = Range(found.range, in: text), isActive(pattern.match) else { continue }
            var captures: [String: String] = [:]
            for (index, name) in pattern.names.enumerated() {
                captures[name] = Range(found.range(withName: "g\(index)"), in: text).map { String(text[$0]) } ?? ""
            }
            return [ExpandHit(match: pattern.match, typed: String(text[range]), separator: "", letterCase: .asWritten, captures: captures)]
        }
        return []
    }
}

extension String {
    /// The first letter as a capital, also after signs: `:hello` → `:Hello`.
    var firstCapitalized: String {
        guard let index = firstIndex(where: \.isLetter) else { return self }
        return self[..<index] + self[index].uppercased() + self[self.index(after: index)...]
    }
}
