import Foundation

/// `match/wm.yml`: the file of the matches that the Settings window makes. The other files of the folder are the user's, and the window
/// does not write them.
public struct ExpandFile: Equatable, Sendable {
    /// Every key of the file: `global_vars` and `imports` stay when the matches change.
    var values: [String: LuaValue] = [:]

    public init() {}

    public static func url(for configURL: URL) -> URL {
        configURL.deletingLastPathComponent().appendingPathComponent("match/wm.yml")
    }

    public var matches: [LuaValue] {
        get { if case .array(let items)? = values["matches"] { items } else { [] } }
        set { values["matches"] = .array(newValue) }
    }

    /// A missing file is an empty one. A file with a mistake throws, so that nothing is written over it.
    public static func read(at url: URL) throws -> ExpandFile {
        guard FileManager.default.fileExists(atPath: url.path) else { return ExpandFile() }
        return try parse(String(contentsOf: url, encoding: .utf8))
    }

    static func parse(_ text: String) throws -> ExpandFile {
        var file = ExpandFile()
        switch try parseYaml(text) {
        case .table(let table): file.values = table
        case .nil: return file
        default: throw ConfigError(message: "wm.yml: the file must be a map")
        }
        if let matches = file.values["matches"], matches != .nil, matches != .table([:]) {
            guard case .array = matches else { throw ConfigError(message: "wm.yml: 'matches' must be a list") }
        }
        var problem: String?
        for match in file.matches { _ = try parseExpandMatch(match, owner: "wm.yml") { problem = problem ?? $0 } }
        if let problem { throw ConfigError(message: problem) }
        return file
    }

    /// Checks the matches as the config does, then writes the file in one step.
    public func write(to url: URL) throws {
        let text = rendered
        guard try Self.parse(text) == self else { throw ConfigError(message: "wm.yml: this text cannot be written as YAML") }
        // A link stays a link.
        let target = url.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: target, options: .atomic)
    }

    var rendered: String {
        "# The matches of the Text Expansion page of the Settings window, which writes this file again: comments are not kept.\n"
            + yamlLines(.table(values)).joined(separator: "\n") + "\n"
    }
}

/// The order of the keys that people read first. The others follow, by name.
private let yamlKeyOrder = ["name", "type", "trigger", "triggers", "regex", "label", "replace", "markdown", "html", "image_path", "form", "imports", "global_vars", "matches"]

/// A value as the lines of a YAML block.
func yamlLines(_ value: LuaValue) -> [String] {
    let indented = { (lines: [String]) in lines.map { $0.isEmpty ? "" : "  " + $0 } }
    /// What stands after `key:` or `-`: a scalar on the same line, or a block under it.
    func attach(_ head: String, _ value: LuaValue) -> [String] {
        switch value {
        case .table(let table) where !table.isEmpty: return [head] + indented(yamlLines(value))
        case .array(let items) where !items.isEmpty: return [head] + indented(yamlLines(value))
        case .string(let text):
            if let block = yamlBlock(text) { return [head + " " + block.header] + indented(block.lines) }
            return [head + " " + yamlQuoted(text)]
        default: return [head + " " + yamlLines(value)[0]]
        }
    }
    switch value {
    case .nil: return ["null"]
    case .bool(let flag): return [flag ? "true" : "false"]
    case .number(let number): return [number == number.rounded() && abs(number) < 9e15 ? String(Int(number)) : String(number)]
    case .string(let text): return [yamlQuoted(text)]
    case .array(let items):
        guard !items.isEmpty else { return ["[]"] }
        return items.flatMap { item -> [String] in
            guard case .table(let table) = item, !table.isEmpty else { return attach("-", item) }
            // `- trigger: a`, with the other keys under the first one.
            let lines = yamlLines(item)
            return ["- " + lines[0]] + indented(Array(lines.dropFirst()))
        }
    case .table(let table):
        guard !table.isEmpty else { return ["{}"] }
        let rank = { (key: String) in yamlKeyOrder.firstIndex(of: key) ?? yamlKeyOrder.count }
        return table.keys.sorted { (rank($0), $0) < (rank($1), $1) }.flatMap { key in
            attach((key.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_-]*/) != nil ? key : yamlQuoted(key)) + ":", table[key]!)
        }
    }
}

/// A text of more than one line as `|`, which reads better. `nil` when the block would change it.
private func yamlBlock(_ text: String) -> (header: String, lines: [String])? {
    let body = text.hasSuffix("\n") ? String(text.dropLast()) : text
    guard body.contains("\n"), !body.hasSuffix("\n"), let first = body.first, !first.isWhitespace,
          !text.unicodeScalars.contains(where: { $0 != "\n" && ($0.properties.generalCategory == .control || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator) })
    else { return nil }
    let lines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard !lines.contains(where: { !$0.isEmpty && $0.allSatisfy(\.isWhitespace) }) else { return nil }
    return (text.hasSuffix("\n") ? "|" : "|-", lines)
}

private func yamlQuoted(_ text: String) -> String {
    var out = "\""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\t": out += "\\t"
        case "\r": out += "\\r"
        default:
            if scalar.value < 0x20 || scalar.value == 0x7F || (0x80...0x9F).contains(scalar.value) || scalar.value == 0x2028 || scalar.value == 0x2029 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    return out + "\""
}

/// The form of a match in the Settings window. A key that the form does not have stays as it is.
public struct ExpandDraft: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case text = "replace", markdown, html, image = "image_path"
    }

    /// Separated by spaces or new lines: a trigger with a space in it stays in the file, which the form does not open.
    public var triggers = ""
    public var kind = Kind.text
    public var text = ""
    public var label = ""
    public var word = false
    public var propagateCase = false
    private var base: [String: LuaValue] = [:]

    public init() {}

    /// `nil`: the match has something that the form cannot show, such as a `regex` or a `form`.
    public init?(_ match: LuaValue) {
        guard case .table(let table) = match else { return nil }
        let names: [String]
        switch (table["trigger"], table["triggers"]) {
        case (let one?, nil): names = [one].compactMap(\.scalarText)
        case (nil, .array(let list)?): names = list.compactMap(\.scalarText)
        default: return nil
        }
        let kinds = Kind.allCases.filter { table[$0.rawValue] != nil }
        guard !names.isEmpty, names.allSatisfy({ !$0.contains(where: \.isWhitespace) }), kinds.count == 1, let content = table[kinds[0].rawValue]?.scalarText else { return nil }
        triggers = names.joined(separator: " ")
        kind = kinds[0]
        text = content
        label = table["label"]?.scalarText ?? ""
        word = table["word"] == .bool(true)
        propagateCase = table["propagate_case"] == .bool(true)
        base = table
    }

    public func match() throws -> LuaValue {
        let names = triggers.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !names.isEmpty else { throw ConfigError(message: "Enter a trigger, like ;sig.") }
        guard !text.isEmpty else { throw ConfigError(message: "Enter what the trigger turns into.") }
        var table = base
        table["trigger"] = names.count == 1 ? .string(names[0]) : nil
        table["triggers"] = names.count == 1 ? nil : .array(names.map(LuaValue.string))
        for other in Kind.allCases { table[other.rawValue] = nil }
        table[kind.rawValue] = .string(text)
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        table["label"] = label.isEmpty ? nil : .string(label)
        table["word"] = word ? .bool(true) : nil
        table["propagate_case"] = propagateCase ? .bool(true) : nil
        return .table(table)
    }
}
