import Foundation

/// Which placeholders a replacement has, next to `{{name}}`.
public enum ExpandSyntax: String, Sendable {
    /// The placeholders of Raycast (`{clipboard}`) and the named ones of VS Code (`$CLIPBOARD`, `${1:name}`). A bare `$1` is text, and
    /// so is a name that wm does not know.
    case named
    /// The whole syntax of a VS Code snippet, and nothing of Raycast: `{date}` can be code.
    case vscode
}

/// A replacement as pieces: text, and the values that go in when the trigger matches.
struct ExpandSnippet {
    indirect enum Part {
        case text(String)
        /// Where the cursor goes.
        case cursor
        /// `fallback` is for a value that is empty.
        case value(Source, fallback: [Part], changes: [Change])
    }

    enum Source {
        /// 0 is the last text that was copied.
        case clipboard(Int)
        case selection, uuid, zone
        case random(radix: Int)
        case file(FilePart)
        case date(Moment)
        case seconds(scale: Double)
        /// The text of another match, by its label or its trigger.
        case snippet(String)
        case field(Field)
        case constant(String)
    }

    enum FilePart { case path, name, base, directory }

    struct Moment {
        /// In the letters of `DateFormatter`. Without it, the styles of the system.
        var format: String?
        var hasDate = true, hasTime = false
        var locale: String?
        var offsets: [(unit: Calendar.Component, count: Int)] = []

        func text(_ now: Date) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            let date = offsets.reduce(now) { calendar.date(byAdding: $1.unit, value: $1.count, to: $0) ?? $0 }
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = .current
            formatter.locale = locale.map(Locale.init(identifier:)) ?? .current
            if let format {
                formatter.dateFormat = format
            } else {
                formatter.dateStyle = hasDate ? .medium : .none
                formatter.timeStyle = hasTime ? .short : .none
            }
            return formatter.string(from: date)
        }
    }

    /// What the form asks for. Two with the same key are one field.
    struct Field {
        var key: String
        var label: String?
        var options: [String] = []
        /// The number of a tabstop. The arguments of Raycast come after them, in the order of the text.
        var order = Int.max
    }

    let parts: [Part]

    init(_ text: String, syntax: ExpandSyntax) {
        guard text.contains("$") || text.contains("{") || syntax == .vscode else {
            parts = [.text(text)]
            return
        }
        var parser = Parser(text, syntax: syntax)
        parts = parser.parts(until: nil) ?? [.text(text)]
    }

    /// The fields to ask for, each with the text that it starts with. One inside the default of another is part of that text.
    var fields: [(field: Field, initial: [Part])] {
        var defaults: [String: (options: [String], parts: [Part])] = [:]
        func collect(_ parts: [Part]) {
            for case .value(let source, let fallback, _) in parts {
                // One place can have the default and another one the options.
                if case .field(let field) = source {
                    let known = defaults[field.key] ?? ([], [])
                    defaults[field.key] = (known.options.isEmpty ? field.options : known.options, known.parts.isEmpty ? fallback : known.parts)
                }
                collect(fallback)
            }
        }
        collect(parts)
        var fields: [(field: Field, initial: [Part])] = []
        for case .value(.field(var field), _, _) in parts where !fields.contains(where: { $0.field.key == field.key }) {
            field.options = defaults[field.key]?.options ?? []
            fields.append((field, defaults[field.key]?.parts ?? []))
        }
        return fields.enumerated().sorted { ($0.element.field.order, $0.offset) < ($1.element.field.order, $1.offset) }.map(\.element)
    }

    /// A form, a list or another match, which can have one.
    var asks: Bool {
        parts.contains { part in
            switch part {
            case .value(.field, _, _), .value(.snippet, _, _): true
            default: false
            }
        }
    }
}

public extension ExpandMatch {
    /// Whether its text can open a form.
    var asks: Bool { content.template.map { ExpandSnippet($0, syntax: syntax).asks } ?? false }
}

// MARK: Changes

extension ExpandSnippet {
    enum Change {
        case uppercase, lowercase, trim, percentEncode, jsonStringify, raw
        case replace(NSRegularExpression, isGlobal: Bool, with: [Piece])

        init?(modifier: String) {
            switch modifier {
            case "uppercase": self = .uppercase
            case "lowercase": self = .lowercase
            case "trim": self = .trim
            case "percent-encode": self = .percentEncode
            case "json-stringify": self = .jsonStringify
            case "raw": self = .raw
            default: return nil
            }
        }

        func apply(to text: String) -> String {
            switch self {
            case .uppercase: return text.uppercased()
            case .lowercase: return text.lowercased()
            case .trim: return text.trimmingCharacters(in: .whitespacesAndNewlines)
            case .percentEncode:
                let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
                return text.addingPercentEncoding(withAllowedCharacters: plain) ?? text
            case .jsonStringify:
                let encoder = JSONEncoder()
                encoder.outputFormatting = .withoutEscapingSlashes
                return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? text
            case .raw: return text
            case .replace(let regex, let isGlobal, let pieces):
                let whole = text as NSString
                let all = regex.matches(in: text, range: NSRange(location: 0, length: whole.length))
                // As in VS Code: without a match, the `else` texts of the format still count.
                guard !all.isEmpty else {
                    let hasElse = pieces.contains { if case .group(_, .choose(_, let other)) = $0 { !other.isEmpty } else { false } }
                    return hasElse ? pieces.map { $0.text { _ in "" } }.joined() : text
                }
                var out = "", last = 0
                for match in isGlobal ? all : Array(all.prefix(1)) {
                    out += whole.substring(with: NSRange(location: last, length: match.range.location - last))
                    out += pieces.map { piece in
                        piece.text { index in
                            guard index < match.numberOfRanges, match.range(at: index).location != NSNotFound else { return "" }
                            return whole.substring(with: match.range(at: index))
                        }
                    }.joined()
                    last = match.range.location + match.range.length
                }
                return out + whole.substring(from: last)
            }
        }
    }

    /// A piece of the format of a transform: text, or `$1`, `${1:/upcase}`, `${1:?yes:no}`.
    enum Piece {
        enum Format {
            case plain, named(String)
            /// `nil`: the group itself.
            case choose(yes: String?, no: String)
        }
        case text(String)
        case group(Int, Format)

        func text(_ group: (Int) -> String) -> String {
            switch self {
            case .text(let text): return text
            case .group(let index, let format):
                let value = group(index)
                switch format {
                case .plain: return value
                case .named(let name): return Self.change(value, name)
                case .choose(let yes, let no): return value.isEmpty ? no : yes ?? value
                }
            }
        }

        private static func change(_ value: String, _ name: String) -> String {
            func words() -> String {
                value.matches(of: /[A-Za-z0-9]+/).map { $0.output.prefix(1).uppercased() + $0.output.dropFirst() }.joined()
            }
            func joined(_ separator: String) -> String {
                value.replacing(/(\p{Ll})(\p{Lu})/) { "\($0.1)\(separator)\($0.2)" }
                    .replacing(/(\p{Lu}|\p{N})(\p{Lu}\p{Ll})/) { "\($0.1)\(separator)\($0.2)" }
                    .replacing(/[\s_-]+/) { _ in separator }.lowercased()
            }
            switch name {
            case "upcase": return value.uppercased()
            case "downcase": return value.lowercased()
            case "capitalize": return value.prefix(1).uppercased() + value.dropFirst()
            case "pascalcase": return words()
            case "camelcase": return words().prefix(1).lowercased() + words().dropFirst()
            case "snakecase": return joined("_")
            case "kebabcase": return joined("-")
            default: return value
            }
        }
    }
}

// MARK: Parsing

private extension ExpandSnippet {
    /// Reads the text once. What is not a whole placeholder stays text: an attempt works on a copy, so a failed one changes nothing.
    struct Parser {
        private static let maxDepth = 20

        private let characters: [Character]
        private let syntax: ExpandSyntax
        private var position = 0
        private var depth = 0
        /// A `${1:` had no end. The ones around it have none either, so they do not read the rest again.
        private var isUnfinished = false
        /// The unnamed arguments so far: each one is a field.
        private var unnamed = 0

        init(_ text: String, syntax: ExpandSyntax) {
            characters = Array(text)
            self.syntax = syntax
        }

        private func peek(_ ahead: Int = 0) -> Character? {
            position + ahead < characters.count ? characters[position + ahead] : nil
        }

        private mutating func accept(_ character: Character) -> Bool {
            guard peek() == character else { return false }
            position += 1
            return true
        }

        private mutating func word(_ isPart: (Character) -> Bool) -> String {
            let start = position
            while let character = peek(), isPart(character) { position += 1 }
            return String(characters[start..<position])
        }

        /// The parts before `end`. `nil`: the text ends first.
        mutating func parts(until end: Character?) -> [Part]? {
            var parts: [Part] = [], text = ""
            func isEscaped(_ next: Character) -> Bool {
                syntax == .vscode ? "$}\\".contains(next) : end != nil && next == "}"
            }
            while let character = peek() {
                if character == end {
                    position += 1
                    return parts + (text.isEmpty ? [] : [.text(text)])
                }
                if character == "\\", let next = peek(1) {
                    if isEscaped(next) {
                        text.append(next)
                        position += 2
                        continue
                    }
                    // `\{clipboard}` is the text `{clipboard}`. Before other text, a backslash is a backslash.
                    var attempt = self
                    attempt.position += 1
                    if syntax == .named, attempt.special() != nil {
                        text += String(characters[(position + 1)..<attempt.position])
                        position = attempt.position
                        continue
                    }
                    if attempt.isUnfinished, end != nil { break }
                }
                // `{{date}}` is a variable of the match.
                if character == "{", peek(1) == "{" {
                    text += "{{"
                    position += 2
                    continue
                }
                var attempt = self
                if let found = attempt.special() {
                    self = attempt
                    if !text.isEmpty { parts.append(.text(text)) }
                    text = ""
                    parts += found
                    continue
                }
                if attempt.isUnfinished, end != nil { break }
                text.append(character)
                position += 1
            }
            isUnfinished = end != nil
            return end == nil ? parts + (text.isEmpty ? [] : [.text(text)]) : nil
        }

        private mutating func special() -> [Part]? {
            guard depth < Self.maxDepth else { return nil }
            depth += 1
            defer { depth -= 1 }
            if accept("$") { return vscode() }
            return syntax == .named && peek() == "{" ? raycast().map { [$0] } : nil
        }

        // MARK: VS Code

        private static func isDigit(_ character: Character) -> Bool { character.isASCII && character.isNumber }
        private static func isName(_ character: Character) -> Bool { character == "_" || character.isASCII && (character.isLetter || character.isNumber) }

        private mutating func vscode() -> [Part]? {
            let isWhole = syntax == .vscode
            let hasBrace = accept("{")
            let digits = word(Self.isDigit)
            if !digits.isEmpty {
                guard let number = Int(digits), isWhole || number > 0 else { return nil }
                if !hasBrace { return isWhole ? tabstop(number) : nil }
                switch peek() {
                case "}" where isWhole:
                    position += 1
                    return tabstop(number)
                case "/" where isWhole:
                    return transform().map { tabstop(number, changes: [$0]) }
                case ":":
                    // `${1:-x}` is of a shell.
                    if !isWhole, let next = peek(1), "-+?=".contains(next) { return nil }
                    position += 1
                    return parts(until: "}").map { tabstop(number, fallback: $0) }
                case "|":
                    position += 1
                    return choices().map { tabstop(number, options: $0) }
                default: return nil
                }
            }
            let name = word(Self.isName)
            guard !name.isEmpty else { return nil }
            let source = Self.variable(name)
            // The variables of an editor (the line, the workspace) have no value here. In a `replace` they are text.
            let isKnown = source != nil || Self.editorOnly.contains(name)
            guard source != nil || isWhole else { return nil }
            let unset = Source.constant("")
            guard hasBrace else { return isKnown ? [.value(source ?? unset, fallback: [], changes: [])] : [.text(name)] }
            switch peek() {
            case "}":
                position += 1
                return isKnown ? [.value(source ?? unset, fallback: [], changes: [])] : [.text(name)]
            case ":":
                position += 1
                return parts(until: "}").map { [.value(source ?? unset, fallback: $0, changes: [])] }
            case "/": return transform().map { [.value(source ?? unset, fallback: [], changes: [$0])] }
            default: return nil
            }
        }

        private func tabstop(_ number: Int, fallback: [Part] = [], options: [String] = [], changes: [Change] = []) -> [Part] {
            guard number > 0 else { return fallback + [.cursor] }
            return [.value(.field(Field(key: "value\(number)", options: options, order: number)), fallback: fallback, changes: changes)]
        }

        private static let editorOnly: Set<String> = [
            "TM_CURRENT_LINE", "TM_CURRENT_WORD", "TM_LINE_INDEX", "TM_LINE_NUMBER", "RELATIVE_FILEPATH", "WORKSPACE_NAME", "WORKSPACE_FOLDER",
            "BLOCK_COMMENT_START", "BLOCK_COMMENT_END", "LINE_COMMENT",
        ]

        private static func variable(_ name: String) -> Source? {
            /// Numbers have the digits 0-9 in every locale.
            func number(_ format: String) -> Source { .date(Moment(format: format, locale: "en_US_POSIX")) }
            func text(_ format: String) -> Source { .date(Moment(format: format)) }
            return switch name {
            case "TM_SELECTED_TEXT": .selection
            case "TM_FILENAME": .file(.name)
            case "TM_FILENAME_BASE": .file(.base)
            case "TM_DIRECTORY": .file(.directory)
            case "TM_FILEPATH": .file(.path)
            case "CLIPBOARD": .clipboard(0)
            case "CURSOR_INDEX": .constant("0")
            case "CURSOR_NUMBER": .constant("1")
            case "CURRENT_YEAR": number("yyyy")
            case "CURRENT_YEAR_SHORT": number("yy")
            case "CURRENT_MONTH": number("MM")
            case "CURRENT_MONTH_NAME": text("LLLL")
            case "CURRENT_MONTH_NAME_SHORT": text("LLL")
            case "CURRENT_DATE": number("dd")
            case "CURRENT_DAY_NAME": text("cccc")
            case "CURRENT_DAY_NAME_SHORT": text("ccc")
            case "CURRENT_HOUR": number("HH")
            case "CURRENT_MINUTE": number("mm")
            case "CURRENT_SECOND": number("ss")
            case "CURRENT_MILLISECOND": number("SSS")
            case "CURRENT_SECONDS_UNIX": .seconds(scale: 1)
            case "CURRENT_MILLISECONDS_UNIX": .seconds(scale: 1000)
            case "CURRENT_TIMEZONE_OFFSET": number("xxx")
            case "CURRENT_TIMEZONE_NAME": .zone
            case "RANDOM": .random(radix: 10)
            case "RANDOM_HEX": .random(radix: 16)
            case "UUID": .uuid
            default: nil
            }
        }

        /// `one,two|}`
        private mutating func choices() -> [String]? {
            var options = [""]
            while let character = peek() {
                position += 1
                if character == "\\", let next = peek(), ",|\\".contains(next) {
                    options[options.count - 1].append(next)
                    position += 1
                } else if character == "," {
                    options.append("")
                } else if character == "|" {
                    return accept("}") ? options : nil
                } else {
                    options[options.count - 1].append(character)
                }
            }
            return nil
        }

        /// The text before `end`, without the backslash of the characters in `escaped`.
        private mutating func raw(until end: Character, escaped: String) -> String? {
            var out = ""
            while let character = peek() {
                position += 1
                if character == end { return out }
                if character == "\\", let next = peek() {
                    position += 1
                    out += escaped.contains(next) ? String(next) : "\\\(next)"
                } else {
                    out.append(character)
                }
            }
            return nil
        }

        /// `/regex/format/options}`
        private mutating func transform() -> Change? {
            guard accept("/"), let pattern = raw(until: "/", escaped: "/") else { return nil }
            var pieces: [Piece] = [], text = ""
            while true {
                guard let character = peek() else { return nil }
                if character == "/" { break }
                if character == "\\", let next = peek(1), "$}\\/".contains(next) {
                    text.append(next)
                    position += 2
                    continue
                }
                var attempt = self
                if character == "$", let piece = attempt.group() {
                    self = attempt
                    pieces += [.text(text), piece]
                    text = ""
                    continue
                }
                text.append(character)
                position += 1
            }
            pieces.append(.text(text))
            position += 1
            let flags = word(\.isLetter)
            var options: NSRegularExpression.Options = []
            if flags.contains("i") { options.insert(.caseInsensitive) }
            if flags.contains("m") { options.insert(.anchorsMatchLines) }
            if flags.contains("s") { options.insert(.dotMatchesLineSeparators) }
            guard accept("}"), let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
            return .replace(regex, isGlobal: flags.contains("g"), with: pieces)
        }

        /// `$1`, `${1}`, `${1:/upcase}`, `${1:+yes}`, `${1:?yes:no}`, `${1:-no}` or `${1:no}`
        private mutating func group() -> Piece? {
            position += 1
            let hasBrace = accept("{")
            guard let index = Int(word(Self.isDigit)) else { return nil }
            if !hasBrace || accept("}") { return .group(index, .plain) }
            guard accept(":") else { return nil }
            if accept("/") { return raw(until: "}", escaped: "}").map { .group(index, .named($0)) } }
            if accept("+") { return raw(until: "}", escaped: "$}\\").map { .group(index, .choose(yes: $0, no: "")) } }
            if accept("?") {
                guard let yes = raw(until: ":", escaped: "$}\\:"), let no = raw(until: "}", escaped: "$}\\") else { return nil }
                return .group(index, .choose(yes: yes, no: no))
            }
            _ = accept("-")
            return raw(until: "}", escaped: "$}\\").map { .group(index, .choose(yes: nil, no: $0)) }
        }

        // MARK: Raycast

        /// `{name key="value" | modifier}`. One that Raycast would not take is text.
        private mutating func raycast() -> Part? {
            guard let next = peek(1), next.isASCII, next.isLowercase else { return nil }
            let rest = String(characters[position..<min(position + 2000, characters.count)])
            guard let found = rest.prefixMatch(of: /\{([a-z]+)((?:\s+[a-z]+=(?:"[^"]*"|[^\s"|{}]+))*)\s*((?:\|\s*[a-z-]+\s*)*)\}/) else { return nil }
            var values: [String: String] = [:]
            for pair in found.2.matches(of: /([a-z]+)=(?:"([^"]*)"|([^\s"|{}]+))/) { values[String(pair.1)] = String(pair.2 ?? pair.3 ?? "") }
            let modifiers = found.3.split(separator: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let changes = modifiers.compactMap(Change.init(modifier:))
            guard changes.count == modifiers.count else { return nil }
            let part: Part
            func takes(_ keys: String...) -> Bool { values.keys.allSatisfy(keys.contains) }
            switch found.1 {
            case "cursor":
                guard takes(), changes.isEmpty else { return nil }
                part = .cursor
            case "clipboard":
                guard takes("offset"), let offset = Int(values["offset"] ?? "0"), offset >= 0 else { return nil }
                part = .value(.clipboard(offset), fallback: [], changes: changes)
            case "selection":
                guard takes() else { return nil }
                part = .value(.selection, fallback: [], changes: changes)
            case "uuid":
                guard takes() else { return nil }
                part = .value(.uuid, fallback: [], changes: changes)
            case "snippet":
                guard takes("name"), let name = values["name"] else { return nil }
                part = .value(.snippet(name), fallback: [], changes: changes)
            case "date", "time", "datetime", "day":
                guard takes("offset", "format", "locale"), let moment = Self.moment(String(found.1), values) else { return nil }
                part = .value(.date(moment), fallback: [], changes: changes)
            case "argument":
                guard takes("name", "default", "options") else { return nil }
                var field = Field(key: "", label: values["name"])
                if let name = values["name"] {
                    // The key of a field has only letters, digits and `_`.
                    field.key = "argument_" + name.utf8.map { String($0, radix: 16) }.joined(separator: "_")
                } else {
                    unnamed += 1
                    field.key = "argument\(unnamed)"
                }
                field.options = (values["options"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                part = .value(.field(field), fallback: values["default"].map { [.text($0)] } ?? [], changes: changes)
            default: return nil
            }
            position += found.0.count
            return part
        }

        private static func moment(_ name: String, _ values: [String: String]) -> Moment? {
            var moment = Moment(format: values["format"], hasDate: name != "time", hasTime: name != "date", locale: values["locale"])
            if let locale = values["locale"] {
                let parsed = Locale(identifier: locale)
                guard values["format"] == nil, !locale.contains("_"), parsed.language.languageCode?.isISOLanguage == true,
                      parsed.region?.isISORegion != false else { return nil }
            }
            if name == "day", moment.format == nil { moment.format = "cccc" }
            for offset in (values["offset"] ?? "").split(whereSeparator: \.isWhitespace) {
                guard let found = offset.wholeMatch(of: /([+-]\d+)([mhdMy])/), let count = Int(found.1) else { return nil }
                let units: [Substring: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "M": .month, "y": .year]
                moment.offsets.append((units[found.2]!, count))
            }
            return moment
        }
    }
}
