import Foundation

/// Reads one YAML document: what Espanso files use. Block and flow collections, every kind of scalar, comments, anchors, aliases and
/// merge keys (`<<`). Not here: complex keys (`? `) and tags, which are read and ignored except `!!str`.
///
/// A plain scalar follows YAML 1.2 (`off` and `yes` are text). A number whose text would change (`1.0`, `007`, `1e3`) stays text,
/// so a replacement shows what was written. A key without a value is left out of its map.
public func parseYaml(_ text: String) throws -> LuaValue {
    var parser = YamlParser(text)
    return try parser.document()
}

private struct YamlParser {
    private typealias Scalar = Unicode.Scalar

    private let s: [Scalar]
    private var i = 0
    private var anchors: [String: LuaValue] = [:]
    private var depth = 0

    init(_ text: String) {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines[0].hasPrefix("\u{FEFF}") { lines[0].unicodeScalars.removeFirst() }
        func isMarker(_ line: String, _ marker: String) -> Bool {
            line.hasPrefix(marker) && (line.count == 3 || line.dropFirst(3).first?.isWhitespace == true)
        }
        // Everything before the first `---` is comments and directives. The document ends at the next marker.
        let isPreamble = { (line: String) in line.hasPrefix("%") || line.hasPrefix("#") || line.allSatisfy(\.isWhitespace) }
        if let start = lines.firstIndex(where: { !isPreamble($0) }), isMarker(lines[start], "---") {
            for index in 0..<start { lines[index] = "" }
            lines[start] = "   " + lines[start].dropFirst(3)
        }
        if let end = lines.firstIndex(where: { isMarker($0, "---") || isMarker($0, "...") }) { lines.removeSubrange(end...) }
        s = Array(lines.joined(separator: "\n").unicodeScalars)
    }

    // MARK: Reading

    private func at(_ index: Int) -> Scalar? { index < s.count ? s[index] : nil }
    private var current: Scalar? { at(i) }
    private var isEnd: Bool { i >= s.count }

    private func isBreak(_ scalar: Scalar?) -> Bool { scalar == nil || scalar == "\n" }
    private func isSpace(_ scalar: Scalar?) -> Bool { scalar == " " || scalar == "\t" }
    private func isBlank(_ scalar: Scalar?) -> Bool { isBreak(scalar) || isSpace(scalar) }

    private var column: Int {
        var start = i
        while start > 0, s[start - 1] != "\n" { start -= 1 }
        return i - start
    }

    private func fail(_ message: String) -> ConfigError {
        let line = s[..<min(i, s.count)].reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        return ConfigError(message: "line \(line): \(message)")
    }

    private mutating func skipSpaces() {
        while isSpace(current) { i += 1 }
    }

    /// Goes to the next token, over blanks, line ends and comments. `true` when a line ended on the way.
    @discardableResult
    private mutating func skipBlank() -> Bool {
        var newLine = false
        while let scalar = current {
            if scalar == "\n" {
                newLine = true
                i += 1
            } else if isSpace(scalar) {
                i += 1
            } else if scalar == "#", i == 0 || isBlank(at(i - 1)) {
                while !isBreak(current) { i += 1 }
            } else {
                break
            }
        }
        return newLine
    }

    private func isDash(_ index: Int) -> Bool { at(index) == "-" && isBlank(at(index + 1)) }

    // MARK: Nodes

    mutating func document() throws -> LuaValue {
        let value = try node(parent: -1, afterKey: false)
        skipBlank()
        guard isEnd else { throw fail("unexpected text after the end of the document") }
        return value
    }

    /// The value after `key:` or `-`, or the whole document. It is indented by more than `parent`; the list of a key may also sit at
    /// the column of the key.
    private mutating func node(parent: Int, afterKey: Bool) throws -> LuaValue {
        depth += 1
        defer { depth -= 1 }
        guard depth < 100 else { throw fail("nested too deeply") }

        var anchor: String?
        var isText = false
        var ownLine = parent < 0
        while true {
            if skipBlank() { ownLine = true }
            let belongs = !isEnd && (!ownLine || column > parent || (afterKey && column == parent && isDash(i)))
            guard belongs, let scalar = current else { return remember(anchor, isText ? .string("") : .nil) }
            if ownLine, let bad = tabInIndentation() { throw bad }
            if scalar == "&" {
                i += 1
                anchor = word()
            } else if scalar == "!" {
                let tag = word()
                isText = tag == "!!str" || tag == "!"
            } else {
                break
            }
        }
        let value: LuaValue
        switch current! {
        case "|", ">": value = .string(try blockScalar(parent: parent))
        case "-" where isDash(i):
            guard ownLine || !afterKey else { throw fail("a list starts on its own line") }
            value = try sequence(column: column)
        case "?" where isBlank(at(i + 1)): throw fail("complex keys ('? ') are not supported")
        default:
            if try startsMapping() {
                guard ownLine || !afterKey else { throw fail("a second ': ' on this line; put the value in quotes") }
                value = try mapping(column: column)
            } else {
                value = try inlineValue(parent: parent, isText: isText)
            }
        }
        return remember(anchor, value)
    }

    private mutating func remember(_ anchor: String?, _ value: LuaValue) -> LuaValue {
        if let anchor { anchors[anchor] = value }
        return value
    }

    private func tabInIndentation() -> ConfigError? {
        var index = i
        while index > 0, s[index - 1] != "\n" {
            index -= 1
            if s[index] == "\t" { return fail("a tab in the indentation; use spaces") }
            if s[index] != " " { return nil }
        }
        return nil
    }

    /// The characters up to a blank or the end of a flow collection: the name of an anchor, an alias or a tag.
    private mutating func word() -> String {
        var out = String.UnicodeScalarView()
        while let scalar = current, !isBlank(scalar), !",[]{}".unicodeScalars.contains(scalar) {
            out.append(scalar)
            i += 1
        }
        return String(out)
    }

    /// An alias, a quoted scalar, a flow collection or a plain scalar.
    private mutating func inlineValue(parent: Int, isText: Bool) throws -> LuaValue {
        switch current! {
        case "*": return try alias()
        case "\"", "'":
            let text = try quoted()
            try endOfLine()
            return .string(text)
        case "[", "{":
            let value = try flow()
            try endOfLine()
            return value
        case "@", "`", "%": throw fail("a value cannot start with '\(current!)'; put it in quotes")
        default:
            let text = try plain(parent: parent)
            return isText ? .string(text) : resolve(text)
        }
    }

    private mutating func alias() throws -> LuaValue {
        i += 1
        let name = word()
        guard let value = anchors[name] else { throw fail("there is no anchor '&\(name)' before this") }
        return value
    }

    private mutating func endOfLine() throws {
        let start = i
        skipSpaces()
        guard isBreak(current) || (current == "#" && i > start) else { throw fail("unexpected text after the value") }
    }

    // MARK: Block collections

    /// Whether a key of a block map starts here: `key:`, `"key":` or `*alias :`, on one line.
    private func startsMapping() throws -> Bool {
        var probe = self
        if probe.current == "\"" || probe.current == "'" {
            _ = try probe.quoted()
            guard !s[i..<probe.i].contains("\n") else { return false }
            probe.skipSpaces()
            return probe.current == ":" && isBlank(at(probe.i + 1))
        }
        if probe.current == "[" || probe.current == "{" { return false }
        while !isBreak(probe.current) {
            if probe.current == ":", isBlank(at(probe.i + 1)) { return true }
            if probe.current == "#", isSpace(at(probe.i - 1)) { return false }
            probe.i += 1
        }
        return false
    }

    private mutating func key() throws -> String {
        let text: String
        if current == "\"" || current == "'" {
            text = try quoted()
            skipSpaces()
        } else {
            let start = i
            while !(current == ":" && isBlank(at(i + 1))) {
                guard !isBreak(current) else { throw fail("expected 'key: value'") }
                i += 1
            }
            text = string(s[start..<i]).trimmingCharacters(in: .whitespaces)
        }
        guard current == ":" else { throw fail("expected ':' after the key '\(text)'") }
        i += 1
        return text
    }

    private mutating func mapping(column: Int) throws -> LuaValue {
        var values: [String: LuaValue] = [:]
        var merged: [LuaValue] = []
        var seen: Set<String> = []
        while true {
            guard current != "-" || !isDash(i), try startsMapping() else { throw fail("expected 'key: value'") }
            let key = try key()
            guard seen.insert(key).inserted || key == "<<" else { throw fail("the key '\(key)' is here twice") }
            let value = try node(parent: column, afterKey: true)
            if key == "<<" { merged.append(value) } else if value != .nil { values[key] = value }
            skipBlank()
            guard !isEnd, self.column >= column else { break }
            guard self.column == column else { throw fail("the indentation does not match the lines above") }
            // The next item of the list that this map is the value of: `key:` and its `- ` share a column.
            if isDash(i) { break }
        }
        return .table(try merge(merged, into: values))
    }

    private func merge(_ sources: [LuaValue], into values: [String: LuaValue]) throws -> [String: LuaValue] {
        var result = values
        for source in sources {
            switch source {
            case .table(let table): result.merge(table) { own, _ in own }
            case .array(let items): result = try merge(items, into: result)
            default: throw fail("'<<' needs a map")
            }
        }
        return result
    }

    private mutating func sequence(column: Int) throws -> LuaValue {
        var items: [LuaValue] = []
        while true {
            i += 1
            items.append(try node(parent: column, afterKey: false))
            skipBlank()
            guard !isEnd, self.column >= column else { break }
            guard self.column == column else { throw fail("the indentation does not match the lines above") }
            // The next key of the map whose value this list is.
            guard isDash(i) else { break }
        }
        return .array(items)
    }

    // MARK: Flow collections

    private mutating func flow() throws -> LuaValue {
        depth += 1
        defer { depth -= 1 }
        guard depth < 100 else { throw fail("nested too deeply") }
        let isMap = current == "{"
        let close: Scalar = isMap ? "}" : "]"
        i += 1
        var items: [LuaValue] = []
        var values: [String: LuaValue] = [:]
        while true {
            skipBlank()
            guard let scalar = current else { throw fail("'\(close)' is missing") }
            if scalar == close {
                i += 1
                return isMap ? .table(values) : .array(items)
            }
            let item = try flowItem()
            skipBlank()
            if current == ":" {
                i += 1
                skipBlank()
                let value: LuaValue = current == "," || current == close ? .nil : try flowItem()
                guard let key = item.scalarText else { throw fail("a key must be text") }
                if !isMap { items.append(.table([key: value])) } else if value != .nil { values[key] = value }
            } else if isMap {
                guard item.scalarText != nil else { throw fail("expected 'key: value'") }
            } else {
                items.append(item)
            }
            skipBlank()
            if current == "," { i += 1 } else if current != close { throw fail("expected ',' or '\(close)'") }
        }
    }

    private mutating func flowItem() throws -> LuaValue {
        switch current {
        case "[", "{": return try flow()
        case "\"", "'": return .string(try quoted())
        case "*": return try alias()
        default: break
        }
        let ends = { (scalar: Scalar?) in scalar == "," || scalar == "[" || scalar == "]" || scalar == "{" || scalar == "}" }
        var text = ""
        while true {
            let start = i
            while !isBreak(current), !ends(current), !(current == ":" && (isBlank(at(i + 1)) || ends(at(i + 1)))),
                  !(current == "#" && isSpace(at(i - 1))) { i += 1 }
            text += string(s[start..<i]).trimmingCharacters(in: .whitespaces)
            // A plain scalar can go on in the next line.
            guard isBreak(current), !isEnd else { break }
            skipBlank()
            guard !isEnd, !ends(current), current != ":" else { break }
            text += " "
        }
        guard !text.isEmpty else { throw fail("a value is missing") }
        return resolve(text)
    }

    // MARK: Scalars

    private func string(_ scalars: ArraySlice<Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    /// The text of the line from here, without a comment and the blanks at its end.
    private mutating func plainLine() throws -> String {
        let start = i
        while !isBreak(current) {
            if current == "#", i > start, isSpace(at(i - 1)) { break }
            if current == ":", isBlank(at(i + 1)) { throw fail("': ' inside a value; put the value in quotes") }
            i += 1
        }
        return string(s[start..<i]).trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    }

    private mutating func plain(parent: Int) throws -> String {
        var text = try plainLine()
        while current == "\n" {
            let lineEnd = i
            var breaks = 0
            while isBlank(current), !isEnd {
                if current == "\n" { breaks += 1 }
                i += 1
            }
            guard !isEnd, column > parent, current != "#" else {
                i = lineEnd
                break
            }
            text += breaks == 1 ? " " : String(repeating: "\n", count: breaks - 1)
            text += try plainLine()
        }
        return text
    }

    private mutating func quoted() throws -> String {
        let quote = current!
        i += 1
        var out = String.UnicodeScalarView()
        // Blanks before a line end are dropped, but not the ones that an escape wrote.
        var kept = 0
        while let scalar = current {
            i += 1
            if scalar == quote {
                guard quote == "'", current == "'" else { return String(out) }
                out.append("'")
                i += 1
            } else if scalar == "\\", quote == "\"" {
                try escape(into: &out)
                kept = out.count
            } else if scalar == "\n" {
                while out.count > kept, isSpace(out.last) { out.removeLast() }
                fold(into: &out)
            } else {
                out.append(scalar)
            }
        }
        throw fail("the quote \(quote) is not closed")
    }

    /// After a line end inside quotes: one becomes a space, and each empty line a line end.
    private mutating func fold(into out: inout String.UnicodeScalarView) {
        var breaks = 1
        while isBlank(current), !isEnd {
            if current == "\n" { breaks += 1 }
            i += 1
        }
        if breaks == 1 { out.append(" ") } else { for _ in 1..<breaks { out.append("\n") } }
    }

    private static let escapes: [Scalar: Scalar] = [
        "0": "\0", "a": "\u{7}", "b": "\u{8}", "t": "\t", "\t": "\t", "n": "\n", "v": "\u{B}", "f": "\u{C}", "r": "\r", "e": "\u{1B}",
        " ": " ", "\"": "\"", "/": "/", "\\": "\\", "N": "\u{85}", "_": "\u{A0}", "L": "\u{2028}", "P": "\u{2029}",
    ]

    private mutating func escape(into out: inout String.UnicodeScalarView) throws {
        guard let scalar = current else { throw fail("the quote \" is not closed") }
        i += 1
        if let plain = Self.escapes[scalar] { return out.append(plain) }
        if scalar == "\n" {
            // The line goes on without a space.
            while isSpace(current) { i += 1 }
            return
        }
        guard let digits = ["x": 2, "u": 4, "U": 8][scalar] else { throw fail("unknown escape '\\\(scalar)' in double quotes") }
        var code = try hex(digits)
        // JSON writes a character above U+FFFF as two halves.
        if (0xD800..<0xDC00).contains(code), current == "\\", at(i + 1) == "u" {
            i += 2
            let low = try hex(4)
            guard (0xDC00..<0xE000).contains(low) else { throw fail("a wrong character code") }
            code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
        }
        guard let character = Scalar(code) else { throw fail("a wrong character code") }
        out.append(character)
    }

    private mutating func hex(_ digits: Int) throws -> UInt32 {
        guard i + digits <= s.count, let code = UInt32(string(s[i..<(i + digits)]), radix: 16) else { throw fail("a wrong character code") }
        i += digits
        return code
    }

    /// `|` keeps the line ends and `>` folds them. The header can have `+` or `-` (what to do with the line ends at the end) and the indentation.
    private mutating func blockScalar(parent: Int) throws -> String {
        let folds = current == ">"
        i += 1
        var chomp: Scalar?
        var indent: Int?
        while let scalar = current, !isBlank(scalar) {
            if scalar == "+" || scalar == "-" {
                chomp = scalar
            } else if let digit = scalar.properties.numericType == .decimal ? Int(String(scalar)) : nil, digit > 0 {
                indent = max(parent, 0) + digit
            } else {
                throw fail("unexpected '\(scalar)' after \(folds ? ">" : "|")")
            }
            i += 1
        }
        try endOfLine()
        while !isBreak(current) { i += 1 }
        i += 1

        var lines: [String] = []
        while !isEnd {
            let start = i
            var spaces = 0
            while current == " ", indent.map({ spaces < $0 }) ?? true {
                spaces += 1
                i += 1
            }
            if isBreak(current) {
                lines.append("")
                i += 1
                continue
            }
            let needed = indent ?? max(spaces, parent + 1)
            guard spaces >= needed else {
                i = start
                break
            }
            indent = needed
            let text = i
            while !isBreak(current) { i += 1 }
            lines.append(string(s[text..<i]))
            i += 1
        }
        i = min(i, s.count)

        let content = lines.lastIndex { !$0.isEmpty }.map { Array(lines[...$0]) } ?? []
        let trailing = lines.count - content.count
        let body = folds ? foldBlock(content) : content.joined(separator: "\n")
        switch chomp {
        case "-": return body
        case "+": return body + String(repeating: "\n", count: trailing + (content.isEmpty ? 0 : 1))
        default: return content.isEmpty ? "" : body + "\n"
        }
    }

    /// Two lines of text join with a space. Empty lines are line ends, and a line that starts with a blank stays on its own.
    private func foldBlock(_ lines: [String]) -> String {
        var out = ""
        var breaks = 0
        var previous: String?
        for line in lines {
            if line.isEmpty {
                breaks += 1
                continue
            }
            if let last = previous {
                let isIndented = [last, line].contains { $0.first == " " || $0.first == "\t" }
                out += breaks == 0 && !isIndented ? " " : String(repeating: "\n", count: breaks + (isIndented ? 1 : 0))
            } else {
                out += String(repeating: "\n", count: breaks)
            }
            out += line
            previous = line
            breaks = 0
        }
        return out
    }

    private func resolve(_ text: String) -> LuaValue {
        switch text {
        case "", "~", "null", "Null", "NULL": return .nil
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        default:
            guard let number = Double(text), number.isFinite, LuaValue.number(number).scalarText == text else { return .string(text) }
            return .number(number)
        }
    }
}
