import Common
import Core

/// `wm expand list --json`.
public func expandListValue(_ matches: [ExpandMatch]) -> LuaValue {
    .array(matches.map { match in
        .table([
            "triggers": .array(match.triggers.map(LuaValue.string)), "regex": match.regex.map(LuaValue.string) ?? .nil,
            "label": match.label.map(LuaValue.string) ?? .nil, "replace": match.content.template.map(LuaValue.string) ?? .nil,
        ])
    })
}

/// `wm expand list`.
public func renderExpandList(_ matches: [ExpandMatch]) -> String {
    renderTable(["trigger", "label", "replace"], matches.map { match in
        let lines = match.content.template?.split(separator: "\n")
        return [match.typedNames, match.label ?? "", truncated(lines.map { String($0.first ?? "") } ?? "function", to: 50)]
    })
}

public extension ExpandMatch {
    /// Every trigger, or the regex.
    var typedNames: String { triggers.isEmpty ? name : triggers.joined(separator: ", ") }
}
