import Foundation
import Core

private let styleKeys = [
    "spacing", "padding", "align", "grow", "width", "height", "min_width", "max_width", "min_height", "max_height", "color",
    "background", "material", "radius", "border_color", "border_width", "font", "font_size", "font_weight", "hidden",
]

private let barKeys = [
    "position", "size", "margin", "displays", "reserve", "blur", "spacing", "padding", "radius", "background", "material", "color",
    "border_color", "border_width", "font", "font_size", "font_weight",
]

/// The keys that a node of `kind` takes, besides the style.
private func contentKeys(_ kind: BarNode.Kind) -> [String] {
    switch kind {
    case .text: ["text"]
    case .icon: ["text", "symbol", "app"]
    case .image: ["path"]
    case .alias: ["item"]
    case .slider: ["value"]
    case .row, .column, .box, .spacer: []
    }
}

/// The `key=value` words of `wm bar set` and `wm bar trigger`: `true`, `false` and numbers are read as such. `nil` when a
/// word has no key.
public func barValues(_ words: [String]) -> [String: LuaValue]? {
    var result: [String: LuaValue] = [:]
    for word in words {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return nil }
        let text = String(word[word.index(after: equals)...])
        result[String(word[..<equals])] = switch text {
        case "true": .bool(true)
        case "false": .bool(false)
        default: Double(text).flatMap { $0.isFinite ? .number($0) : nil } ?? .string(text)
        }
    }
    return result
}

/// The words of `wm bar press <id>... [--at <x>] [--button left|right] [url]`: the ids to try in order, the x where the
/// menu opens, and what opens when the menu bar shows none of them (a word with a scheme).
public struct BarPress: Equatable, Sendable {
    public var ids: [String] = []
    public var at: Double?
    public var right = false
    public var fallback: URL?

    /// `nil` without an id, or with an option that has a wrong value.
    public init?(_ words: [String]) {
        var rest = words[...]
        while let word = rest.popFirst() {
            switch word {
            case "--at":
                guard let text = rest.popFirst(), let x = Double(text), x.isFinite else { return nil }
                at = x
            case "--button":
                guard let text = rest.popFirst(), ["left", "right"].contains(text) else { return nil }
                right = text == "right"
            case _ where word.contains(":"):
                fallback = URL(string: word)
            default:
                ids.append(word)
            }
        }
        guard !ids.isEmpty else { return nil }
    }
}

private func color(_ fields: Fields, _ key: String) throws -> Color? {
    guard let text = try fields.string(key) else { return nil }
    guard let color = parseColor(text) else { throw ConfigError(message: "\(fields.owner): '\(key)' must be a color like \"#rrggbb\" or \"#rrggbbaa\"") }
    return color
}

/// A number for every side, `{ vertical, horizontal }` or `{ top, right, bottom, left }`.
private func padding(_ fields: Fields) throws -> BarInsets? {
    if case .number? = fields.values["padding"] {
        let all = try fields.number("padding", min: 0)!
        return BarInsets(top: all, right: all, bottom: all, left: all)
    }
    guard let sides = try fields.numbers("padding", in: 0...1000) else { return nil }
    switch sides.count {
    case 2: return BarInsets(top: sides[0], right: sides[1], bottom: sides[0], left: sides[1])
    case 4: return BarInsets(top: sides[0], right: sides[1], bottom: sides[2], left: sides[3])
    default: throw ConfigError(message: "\(fields.owner): 'padding' must be a number, { vertical, horizontal } or { top, right, bottom, left }")
    }
}

private func applyStyle(_ fields: Fields, to style: inout BarStyle) throws {
    if let value = try fields.number("spacing", min: 0) { style.spacing = value }
    if let value = try padding(fields) { style.padding = value }
    if let value = try fields.choice("align", BarStyle.Align.self) { style.align = value }
    style.grow = try fields.number("grow", min: 0)
    style.width = try fields.number("width", min: 0)
    style.height = try fields.number("height", min: 0)
    style.minWidth = try fields.number("min_width", min: 0)
    style.maxWidth = try fields.number("max_width", min: 0)
    style.minHeight = try fields.number("min_height", min: 0)
    style.maxHeight = try fields.number("max_height", min: 0)
    style.color = try color(fields, "color")
    style.background = try color(fields, "background")
    style.material = try fields.choice("material", BarMaterial.self)
    style.radius = try fields.number("radius", min: 0) ?? style.radius
    style.borderColor = try color(fields, "border_color")
    style.borderWidth = try fields.number("border_width", min: 0) ?? style.borderWidth
    style.font = try fields.string("font")
    style.fontSize = try fields.number("font_size", min: 4, max: 200)
    style.fontWeight = try fields.choice("font_weight", BarStyle.Weight.self)
    style.hidden = try fields.bool("hidden") ?? false
}

/// The `text` of a node: a number or a boolean shows as Lua prints it, so `self:set { text = 3 }` works.
private func content(_ fields: Fields, _ key: String) throws -> String? {
    switch fields.values[key] {
    case .number(let number)?:
        return number == number.rounded() && abs(number) < 9e15 ? String(Int(number)) : String(number)
    case .bool(let flag)?:
        return String(flag)
    default:
        return try fields.string(key)
    }
}

func parseBarProps(kind: BarNode.Kind, _ value: LuaValue) throws -> BarNode {
    let owner = "wm.ui.\(kind.rawValue)"
    // An empty Lua table is an empty array.
    let value = value == .array([]) ? .table([:]) : value
    let fields = try Fields(value, owner: owner, allowed: styleKeys + contentKeys(kind) + ["drag", "drag_mods", "closes"])
    var node = BarNode(kind: kind)
    try applyStyle(fields, to: &node.style)
    node.drag = try content(fields, "drag")
    let mods = try fields.strings("drag_mods") ?? []
    guard mods.allSatisfy(["cmd", "alt", "ctrl", "shift"].contains) else {
        throw ConfigError(message: "\(owner): 'drag_mods' must be a list of \"cmd\", \"alt\", \"ctrl\" and \"shift\"")
    }
    node.dragModifiers = Set(mods)
    node.closesPopup = try fields.bool("closes") ?? false
    switch kind {
    case .text, .icon: node.content = try content(fields, "text") ?? ""
    case .image: node.content = try fields.string("path") ?? ""
    case .alias: node.content = try fields.string("item") ?? ""
    case .slider: node.content = String(Int((try fields.number("value", min: 0, max: 100) ?? 0).rounded()))
    case .row, .column, .box, .spacer: break
    }
    if kind == .icon {
        node.symbol = try fields.string("symbol")
        node.app = try fields.string("app")
    }
    return node
}

func parseBarSettings(_ value: LuaValue) throws -> BarSpec {
    let value = value == .array([]) ? .table([:]) : value
    let fields = try Fields(value, owner: "wm.bar", allowed: barKeys)
    var bar = BarSpec()
    if let position = try fields.choice("position", BarSpec.Position.self) { bar.position = position }
    if let size = try fields.number("size", min: 8, max: 600) { bar.size = size }
    if let margin = try fields.number("margin", min: 0, max: 200) { bar.margin = margin }
    if let displays = try fields.numberOrString("displays", min: 1) { bar.displays = displays }
    if let reserve = try fields.bool("reserve") { bar.reserve = reserve }
    if bar.position.isVertical { bar.style.padding = BarInsets(top: 8, right: 0, bottom: 8, left: 0) }
    try applyStyle(fields, to: &bar.style)
    if let blur = try fields.number("blur", min: 0, max: 100) { bar.blur = Int(blur.rounded()) }
    if bar.blur > 0, bar.style.material != nil {
        throw ConfigError(message: "wm.bar: 'blur' is for a bar without 'material': the glass has its own blur")
    }
    // Glass with no tint stays as macOS draws it. A blur shows only through a see-through color.
    if bar.style.background == nil, bar.style.material == nil {
        bar.style.background = Color(red: 0.118, green: 0.118, blue: 0.18, alpha: bar.blur > 0 ? 0.6 : 1)
    }
    return bar
}

/// A node of `wm.ui._flush`: `{ kind, key, events, props, children, popup }`.
private func parseBarNode(_ value: LuaValue) throws -> BarNode {
    let fields = try Fields(value, owner: "wm.bar", allowed: ["kind", "key", "events", "props", "children", "popup"])
    guard let kind = try fields.choice("kind", BarNode.Kind.self), let key = try fields.integer("key", min: 1) else {
        throw ConfigError(message: "wm.bar: a node without a kind")
    }
    var node = try parseBarProps(kind: kind, fields.values["props"] ?? .table([:]))
    node.key = key
    node.events = Set(try (fields.strings("events") ?? []).compactMap(BarNode.Event.init(rawValue:)))
    node.children = try (fields.list("children") ?? []).map(parseBarNode)
    if let popup = fields.values["popup"] { node.popup = [try parseBarNode(popup)] }
    return node
}

/// What `wm.ui._flush` commits: a list of `{ settings, start, center, ["end"] }`.
func parseBars(_ value: LuaValue) throws -> [BarSpec] {
    let list: [LuaValue] = if case .array(let items) = value { items } else { [] }
    return try list.map { item in
        let fields = try Fields(item, owner: "wm.bar", allowed: ["settings", "start", "center", "end"])
        var bar = try parseBarSettings(fields.values["settings"] ?? .table([:]))
        bar.start = try (fields.list("start") ?? []).map(parseBarNode)
        bar.center = try (fields.list("center") ?? []).map(parseBarNode)
        bar.end = try (fields.list("end") ?? []).map(parseBarNode)
        return bar
    }
}
