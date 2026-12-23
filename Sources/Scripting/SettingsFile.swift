import Core
import Foundation

/// The file that the Settings window and `wm config` write, next to `init.lua`. wm reads it before `init.lua` runs, so a
/// `wm.config` call in `init.lua` wins over it.
public let settingsFileName = "settings.toml"

public func settingsURL(for configURL: URL) -> URL {
    configURL.deletingLastPathComponent().appendingPathComponent(settingsFileName)
}

/// The value of a key of `settings.toml`: one string, boolean or number, or a list of them on one line.
public enum SettingsValue: Equatable, Sendable {
    case scalar(TomlValue)
    case list([TomlValue])

    public var luaValue: LuaValue {
        switch self {
        case .scalar(let value): value.luaValue
        case .list(let values): .array(values.map(\.luaValue))
        }
    }

    /// The value as it is written in the file.
    public var rendered: String {
        switch self {
        case .scalar(let value): value.rendered
        case .list(let values): "[" + values.map(\.rendered).joined(separator: ", ") + "]"
        }
    }
}

extension TomlValue {
    var luaValue: LuaValue {
        switch self {
        case .string(let text): .string(text)
        case .bool(let flag): .bool(flag)
        case .int(let number): .number(Double(number))
        case .double(let number): .number(number)
        }
    }

    var rendered: String {
        switch self {
        case .string(let text): tomlString(text)
        case .bool(let flag): flag ? "true" : "false"
        case .int(let number): String(number)
        case .double(let number): number == number.rounded() && abs(number) < 1e15 ? String(format: "%.1f", number) : String(number)
        }
    }
}

public enum SettingsLineKind: Equatable, Sendable {
    /// An empty line, or a comment.
    case blank
    /// `[gaps]`, `[workspace.gaps]`.
    case table([String])
    /// `[[rule]]`, `[[workspace]]`.
    case arrayTable([String])
    case entry(key: String, value: SettingsValue)
}

public struct SettingsLine: Equatable, Sendable {
    public var number: Int
    public var kind: SettingsLineKind
}

/// The lines of `text`, one entry for each. Anything that wm cannot read is an error with its line number, so the file is
/// never half read: this is the same check that every edit of the file starts with.
public func scanSettings(_ text: String) throws -> [SettingsLine] {
    // "\r\n" is one Character in Swift: make it "\n" first, so the split gives the right line numbers.
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
    var result: [SettingsLine] = []
    for (offset, raw) in lines.enumerated() {
        let number = offset + 1
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") {
            result.append(SettingsLine(number: number, kind: .blank))
            continue
        }
        if line.hasPrefix("[") {
            let header = stripComment(line)
            let isArray = header.hasPrefix("[[")
            guard isArray ? header.hasSuffix("]]") : header.hasSuffix("]") else {
                throw TomlError(line: number, message: "'\(header)' is not a valid table header")
            }
            let depth = isArray ? 2 : 1
            let inner = String(header.dropFirst(depth).dropLast(depth))
            let path = inner.split(separator: ".", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard !path.isEmpty, path.allSatisfy(isBareKey) else { throw TomlError(line: number, message: "'\(header)' is not a valid table name") }
            result.append(SettingsLine(number: number, kind: isArray ? .arrayTable(path) : .table(path)))
            continue
        }
        guard let equals = line.firstIndex(of: "=") else { throw TomlError(line: number, message: "expected `key = value`") }
        let key = line[..<equals].trimmingCharacters(in: .whitespaces)
        guard isBareKey(key) else { throw TomlError(line: number, message: "'\(key)' is not a valid key") }
        let chars = Array(line[line.index(after: equals)...])
        var index = 0
        while index < chars.count, chars[index] == " " || chars[index] == "\t" { index += 1 }
        let value: SettingsValue
        if index < chars.count, chars[index] == "[" {
            value = .list(try parseList(chars, from: index, line: number))
        } else if index < chars.count, chars[index] == "{" {
            throw TomlError(line: number, message: "inline tables are not supported: write a [table] for '\(key)'")
        } else {
            value = .scalar(try parseValue(chars, line: number))
        }
        result.append(SettingsLine(number: number, kind: .entry(key: key, value: value)))
    }
    return result
}

/// The `[a, b, c]` that starts at `start`, on one line.
private func parseList(_ chars: [Character], from start: Int, line: Int) throws -> [TomlValue] {
    var index = start + 1
    var items: [TomlValue] = []
    func skipSpaces() { while index < chars.count, chars[index] == " " || chars[index] == "\t" { index += 1 } }
    while true {
        skipSpaces()
        guard index < chars.count, chars[index] != "#" else { throw TomlError(line: line, message: "the list is not closed (a list must fit on one line)") }
        if chars[index] == "]" {
            index += 1
            break
        }
        let (value, next) = try parseScalar(chars, from: index, line: line, stopAt: [",", "]"])
        items.append(value)
        index = next
        skipSpaces()
        guard index < chars.count, chars[index] != "#" else { throw TomlError(line: line, message: "the list is not closed (a list must fit on one line)") }
        if chars[index] == "," {
            index += 1
        } else if chars[index] != "]" {
            throw TomlError(line: line, message: "expected , or ] in the list, found '\(chars[index])'")
        }
    }
    let rest = String(chars[index...]).trimmingCharacters(in: .whitespaces)
    guard rest.isEmpty || rest.hasPrefix("#") else { throw TomlError(line: line, message: "unexpected text after the list: '\(rest)'") }
    return items
}

public struct SettingsRule: Equatable, Sendable {
    public var spec: LuaValue
    public var line: Int
}

public struct SettingsWorkspace: Equatable, Sendable {
    public var name: String
    public var spec: LuaValue
    public var line: Int
}

/// What `settings.toml` says: the `wm.config` table, the `[[rule]]` tables and the `[[workspace]]` tables.
public struct SettingsDocument: Equatable, Sendable {
    public var config: [String: LuaValue] = [:]
    public var rules: [SettingsRule] = []
    public var workspaces: [SettingsWorkspace] = []

    public init() {}

    /// The dotted path of each value of `config`, like `gaps.inner`.
    public var configKeys: [String] { flattenConfigKeys(.table(config)) }

    /// The words for a layout that are not built-in. Only `init.lua`, which runs later, says whether `wm.layout` defines them.
    public var layoutNames: [String] {
        func names(in value: LuaValue, key: String = "") -> [String] {
            switch value {
            case .string(let word) where key == "layout": [word]
            case .table(let table): (key == "modes" ? Array(table.keys) : []) + table.flatMap { names(in: $0.value, key: $0.key) }
            default: []
            }
        }
        let tables = [.table(config)] + rules.map(\.spec) + workspaces.map(\.spec)
        return Set(tables.flatMap { names(in: $0) }).filter { LayoutKind(rawValue: $0) == nil }.sorted()
    }

    /// Checks every value like the config file does, and throws the first error. Nothing is applied. `scripts`: the names that a
    /// layout may have besides the built-in ones.
    public func validate(scripts: [String] = []) throws {
        do {
            var scratch = Settings()
            scratch.scriptLayouts = Dictionary(uniqueKeysWithValues: scripts.map { ($0, 0) })
            try applyConfig(.table(config), to: &scratch)
            for rule in rules { _ = try parseRule(rule.spec, scripts: scripts) }
            for workspace in workspaces { _ = try parseWorkspaceRule(name: workspace.name, workspace.spec, scripts: scripts) }
        } catch let error as ConfigError {
            throw ConfigError(message: "\(settingsFileName): " + error.message
                .replacingOccurrences(of: "wm.config: ", with: "")
                .replacingOccurrences(of: "wm.rule: ", with: "[[rule]] ")
                .replacingOccurrences(of: "wm.workspace: ", with: "[[workspace]] "))
        }
    }
}

/// The dotted path of each leaf of a table: `{ gaps = { inner = 4 } }` gives `gaps.inner`. A list is a leaf.
public func flattenConfigKeys(_ value: LuaValue, prefix: String = "") -> [String] {
    guard case .table(let table) = value else { return prefix.isEmpty ? [] : [prefix] }
    return table.keys.sorted().flatMap { key -> [String] in
        let path = prefix.isEmpty ? key : prefix + "." + key
        guard case .table(let inner)? = table[key] else { return [path] }
        return inner.isEmpty ? [] : flattenConfigKeys(.table(inner), prefix: path)
    }
}

/// Reads `settings.toml`. The tables other than `[[rule]]` and `[[workspace]]` make up the config.
public func parseSettings(_ text: String) throws -> SettingsDocument {
    enum Target { case root([String]), rule([String]), workspace([String]) }

    var config: [String: LuaValue] = [:]
    var rules: [(spec: [String: LuaValue], line: Int)] = []
    var workspaces: [(spec: [String: LuaValue], line: Int)] = []
    var target = Target.root([])
    var seen: Set<String> = []

    func insert(_ value: LuaValue, key: String, at path: [String], into dict: inout [String: LuaValue], line: Int) throws {
        guard let head = path.first else {
            if dict[key] != nil { throw TomlError(line: line, message: "the key '\(key)' is set twice") }
            dict[key] = value
            return
        }
        var child: [String: LuaValue]
        switch dict[head] {
        case nil: child = [:]
        case .table(let table)?: child = table
        default: throw TomlError(line: line, message: "'\(head)' is a value, not a table")
        }
        try insert(value, key: key, at: Array(path.dropFirst()), into: &child, line: line)
        dict[head] = .table(child)
    }

    func ensureTable(at path: [String], in dict: inout [String: LuaValue], line: Int) throws {
        guard let head = path.first else { return }
        var child: [String: LuaValue]
        switch dict[head] {
        case nil: child = [:]
        case .table(let table)?: child = table
        default: throw TomlError(line: line, message: "'\(head)' is a value, not a table")
        }
        try ensureTable(at: Array(path.dropFirst()), in: &child, line: line)
        dict[head] = .table(child)
    }

    for entry in try scanSettings(text) {
        switch entry.kind {
        case .blank:
            continue
        case .arrayTable(let path):
            guard path == ["rule"] || path == ["workspace"] else {
                throw TomlError(line: entry.number, message: "only [[rule]] and [[workspace]] are lists of tables")
            }
            if path == ["rule"] {
                rules.append(([:], entry.number))
                target = .rule([])
            } else {
                workspaces.append(([:], entry.number))
                target = .workspace([])
            }
        case .table(let path):
            let name: String
            switch path[0] {
            case "rule":
                guard !rules.isEmpty else { throw TomlError(line: entry.number, message: "[\(path.joined(separator: "."))] needs a [[rule]] above it") }
                target = .rule(Array(path.dropFirst()))
                name = "rule#\(rules.count):" + path.dropFirst().joined(separator: ".")
                try ensureTable(at: Array(path.dropFirst()), in: &rules[rules.count - 1].spec, line: entry.number)
            case "workspace":
                guard !workspaces.isEmpty else { throw TomlError(line: entry.number, message: "[\(path.joined(separator: "."))] needs a [[workspace]] above it") }
                target = .workspace(Array(path.dropFirst()))
                name = "workspace#\(workspaces.count):" + path.dropFirst().joined(separator: ".")
                try ensureTable(at: Array(path.dropFirst()), in: &workspaces[workspaces.count - 1].spec, line: entry.number)
            default:
                target = .root(path)
                name = "root:" + path.joined(separator: ".")
                try ensureTable(at: path, in: &config, line: entry.number)
            }
            guard seen.insert(name).inserted else { throw TomlError(line: entry.number, message: "the table [\(path.joined(separator: "."))] is set twice") }
        case .entry(let key, let value):
            switch target {
            case .root(let path): try insert(value.luaValue, key: key, at: path, into: &config, line: entry.number)
            case .rule(let path): try insert(value.luaValue, key: key, at: path, into: &rules[rules.count - 1].spec, line: entry.number)
            case .workspace(let path): try insert(value.luaValue, key: key, at: path, into: &workspaces[workspaces.count - 1].spec, line: entry.number)
            }
        }
    }

    var document = SettingsDocument()
    document.config = config
    document.rules = rules.map { SettingsRule(spec: .table($0.spec), line: $0.line) }
    var names: Set<String> = []
    for item in workspaces {
        var spec = item.spec
        let name: String
        switch spec["name"] {
        case .string(let text)?: name = text
        case .number(let number)?: name = number == number.rounded() ? String(Int(number)) : String(number)
        default: throw TomlError(line: item.line, message: "a [[workspace]] needs a name, like name = \"3\"")
        }
        spec["name"] = nil
        guard names.insert(name).inserted else { throw TomlError(line: item.line, message: "the workspace '\(name)' is set twice") }
        document.workspaces.append(SettingsWorkspace(name: name, spec: .table(spec), line: item.line))
    }
    return document
}

/// Reads and checks the file at `url`, except the names in `layoutNames`. A missing file is an empty document.
public func readSettings(at url: URL) throws -> SettingsDocument {
    guard FileManager.default.fileExists(atPath: url.path) else { return SettingsDocument() }
    let text: String
    do { text = try String(contentsOf: url, encoding: .utf8) } catch {
        throw ConfigError(message: "\(settingsFileName): cannot read the file: \(error.localizedDescription)")
    }
    do {
        let document = try parseSettings(text)
        try document.validate(scripts: document.layoutNames)
        return document
    } catch let error as TomlError {
        throw ConfigError(message: "\(settingsFileName) \(error)")
    }
}

/// Checks `text`, as `readSettings` does, then writes it to `url` (atomically). Throws, and leaves the file as it is, when `text`
/// is not valid.
public func writeSettings(_ text: String, to url: URL) throws {
    do {
        let document = try parseSettings(text)
        try document.validate(scripts: document.layoutNames)
    } catch let error as TomlError {
        throw ConfigError(message: "\(settingsFileName) \(error)")
    }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url, options: .atomic)
}

/// Edits the text of `settings.toml` one line at a time, so the comments, the blank lines and the order of everything that
/// the edit does not touch stay as the user wrote them. Each function starts by reading the whole text, and throws without
/// changing anything when the file has an error.
public enum SettingsEditor {
    // MARK: Config keys

    /// `path` (like `["gaps", "inner"]`) set to `value`: the line is replaced, or added to its table.
    public static func set(_ text: String, path: [String], value: SettingsValue) throws -> String {
        guard let key = path.last else { return text }
        let table = Array(path.dropLast())
        let scan = try scanOrThrow(text)
        var raw = rawLines(text)
        let line = "\(key) = \(value.rendered)"

        if let (header, body) = section(scan, table: table) {
            if let index = body.first(where: { isEntry(scan[$0], key: key) }) {
                raw[index] = indent(of: raw[index]) + line
            } else if let last = body.last(where: { isEntry(scan[$0], key: nil) }) {
                raw.insert(line, at: last + 1)
            } else if let header {
                raw.insert(line, at: header + 1)
            } else {
                // The top of the file has no key yet: put it above the first table, and above the comments that belong to it.
                if let firstHeader = scan.firstIndex(where: { isHeader($0) }) {
                    var at = firstHeader
                    while at > 0, scan[at - 1].kind == .blank, !raw[at - 1].trimmingCharacters(in: .whitespaces).isEmpty { at -= 1 }
                    raw.insert(contentsOf: [line, ""], at: at)
                } else {
                    while raw.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { raw.removeLast() }
                    raw.append(contentsOf: [line, ""])
                }
            }
        } else {
            append(&raw, ["[\(table.joined(separator: "."))]", line])
        }
        return raw.joined(separator: "\n")
    }

    /// `path` removed from the file. A table that this leaves empty goes too. The text is the same when the key is not there.
    public static func reset(_ text: String, path: [String]) throws -> String {
        guard let key = path.last else { return text }
        let table = Array(path.dropLast())
        let scan = try scanOrThrow(text)
        guard let (header, body) = section(scan, table: table), let index = body.first(where: { isEntry(scan[$0], key: key) }) else { return text }
        var raw = rawLines(text)
        raw.remove(at: index)
        guard let header else {
            // The top of the file: do not leave empty lines where the key was.
            while raw.first?.trimmingCharacters(in: .whitespaces).isEmpty == true, raw.count > 1 { raw.removeFirst() }
            if index > 0, index < raw.count, raw[index - 1].trimmingCharacters(in: .whitespaces).isEmpty,
               raw[index].trimmingCharacters(in: .whitespaces).isEmpty, index < raw.count - 1 {
                raw.remove(at: index)
            }
            return raw.joined(separator: "\n")
        }
        // Nothing but empty lines left in the table: remove the header and those lines. The empty line above the header stays, to
        // keep the next table apart from the one before.
        let end = body.upperBound - 1
        if ((header + 1)..<end).allSatisfy({ raw[$0].trimmingCharacters(in: .whitespaces).isEmpty }) {
            raw.removeSubrange(header..<end)
        }
        return raw.joined(separator: "\n")
    }

    // MARK: [[rule]] and [[workspace]]

    /// How many `[[kind]]` blocks the text has.
    public static func blockCount(_ text: String, kind: String) throws -> Int {
        blocks(try scanOrThrow(text), kind: kind).count
    }

    /// A new `[[kind]]` block at the end of the file.
    public static func appendBlock(_ text: String, kind: String, entries: [(key: String, value: SettingsValue)]) throws -> String {
        _ = try scanOrThrow(text)
        var raw = rawLines(text)
        append(&raw, ["[[\(kind)]]"] + entries.map { "\($0.key) = \($0.value.rendered)" })
        return raw.joined(separator: "\n")
    }

    /// The block `index` of `kind`, without its lines.
    public static func removeBlock(_ text: String, kind: String, index: Int) throws -> String {
        let scan = try scanOrThrow(text)
        guard let range = blocks(scan, kind: kind)[safe: index] else { return text }
        var raw = rawLines(text)
        let from = range.lowerBound > 0 && raw[range.lowerBound - 1].trimmingCharacters(in: .whitespaces).isEmpty ? range.lowerBound - 1 : range.lowerBound
        raw.removeSubrange(from..<range.upperBound)
        return raw.joined(separator: "\n")
    }

    /// `key` of the block `index` of `kind` set to `value`. The table of the block, like `[workspace.gaps]`, is not touched.
    public static func setBlockKey(_ text: String, kind: String, index: Int, key: String, value: SettingsValue) throws -> String {
        let scan = try scanOrThrow(text)
        guard let range = blocks(scan, kind: kind)[safe: index] else { return text }
        var raw = rawLines(text)
        let body = topBody(scan, of: range)
        let line = "\(key) = \(value.rendered)"
        if let at = body.first(where: { isEntry(scan[$0], key: key) }) {
            raw[at] = indent(of: raw[at]) + line
        } else {
            raw.insert(line, at: (body.last(where: { isEntry(scan[$0], key: nil) }) ?? range.lowerBound) + 1)
        }
        return raw.joined(separator: "\n")
    }

    public static func removeBlockKey(_ text: String, kind: String, index: Int, key: String) throws -> String {
        let scan = try scanOrThrow(text)
        guard let range = blocks(scan, kind: kind)[safe: index],
              let at = topBody(scan, of: range).first(where: { isEntry(scan[$0], key: key) })
        else { return text }
        var raw = rawLines(text)
        raw.remove(at: at)
        return raw.joined(separator: "\n")
    }

    // MARK: Helpers

    private static func scanOrThrow(_ text: String) throws -> [SettingsLine] {
        do { return try scanSettings(text) } catch let error as TomlError {
            throw ConfigError(message: "\(settingsFileName) \(error)")
        }
    }

    private static func rawLines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private static func isHeader(_ line: SettingsLine) -> Bool {
        switch line.kind {
        case .table, .arrayTable: true
        default: false
        }
    }

    /// An entry of `key`, or any entry when `key` is `nil`.
    private static func isEntry(_ line: SettingsLine, key: String?) -> Bool {
        guard case .entry(let name, _) = line.kind else { return false }
        return key == nil || name == key
    }

    private static func indent(of line: String) -> String { String(line.prefix(while: { $0 == " " || $0 == "\t" })) }

    /// The header line of `[a.b]` (`nil` for the top of the file) and the lines under it, up to the next header.
    private static func section(_ scan: [SettingsLine], table: [String]) -> (header: Int?, body: Range<Int>)? {
        var start = 0
        var header: Int?
        if !table.isEmpty {
            guard let found = scan.firstIndex(where: { $0.kind == .table(table) }) else { return nil }
            header = found
            start = found + 1
        }
        let end = scan[start...].firstIndex(where: { isHeader($0) }) ?? scan.count
        return (header, start..<end)
    }

    /// The lines of each `[[kind]]` block, with its `[kind.x]` tables, without the empty lines and comments at its end.
    private static func blocks(_ scan: [SettingsLine], kind: String) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for (start, line) in scan.enumerated() where line.kind == .arrayTable([kind]) {
            var end = start + 1
            while end < scan.count {
                switch scan[end].kind {
                case .arrayTable: break
                case .table(let path) where path.first != kind: break
                default:
                    end += 1
                    continue
                }
                break
            }
            while end > start + 1, scan[end - 1].kind == .blank { end -= 1 }
            result.append(start..<end)
        }
        return result
    }

    /// The lines of a block that come before its first `[kind.x]` table: the keys of the block itself.
    private static func topBody(_ scan: [SettingsLine], of range: Range<Int>) -> Range<Int> {
        let sub = ((range.lowerBound + 1)..<range.upperBound).first(where: { isHeader(scan[$0]) }) ?? range.upperBound
        return (range.lowerBound + 1)..<sub
    }

    /// `lines` at the end, after an empty line, and the text ends with a new line.
    private static func append(_ raw: inout [String], _ lines: [String]) {
        while raw.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { raw.removeLast() }
        if !raw.isEmpty { raw.append("") }
        raw.append(contentsOf: lines)
        raw.append("")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
