import Core
import Foundation

/// What `wm migrate espanso` wrote, or would write.
public struct EspansoMigration: Sendable, Equatable {
    public struct File: Sendable, Equatable {
        public var url: URL
        public var text: String
        public var matches: Int
    }

    /// `expand.lua` next to `init.lua`, then a file for each YAML file outside the Espanso folder.
    public var files: [File] = []
    /// What is not the same in wm.
    public var problems: [String] = []
    /// The line that `init.lua` needs, or `nil` when it has it.
    public var initLine: String?
}

private let loadLine = #"if wm.expand then require("expand") end"#

/// Turns the config of Espanso into Lua. It changes nothing: `apply` writes the files.
///
/// A YAML file outside the Espanso folder is one that the user keeps apart, often for private text, so its matches go in a Lua file
/// next to it and not in the config folder, which can be in a repository.
public func planEspansoMigration(from folder: URL, config: URL) throws -> EspansoMigration {
    let espanso = try readEspanso(folder: folder)
    let root = folder.resolvingSymlinksInPath().path
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var writer = LuaWriter(folder: root, home: home)
    var plan = EspansoMigration()
    plan.problems = espanso.problems

    var body = "", count = 0, includes: [String] = []
    for file in espanso.files {
        let text = file.matches.map { writer.match($0) }.joined()
        if file.path.hasPrefix(root + "/") {
            body += "\n-- \(file.path.dropFirst(root.count + 1))\n" + text
            count += file.matches.count
        } else {
            let url = URL(fileURLWithPath: file.path).deletingPathExtension().appendingPathExtension("lua")
            let header = "-- Text expansions of wm, from \(URL(fileURLWithPath: file.path).lastPathComponent). expand.lua loads this file; after a change, run `wm daemon reload`.\n"
            plan.files.append(.init(url: url, text: header + text, matches: file.matches.count))
            includes.append(writer.path(url.path))
        }
    }
    var text = "-- Text expansions, made by `wm migrate espanso`. This file is yours now. See https://wm.garcez.dev/docs/expand\n"
    text += writer.options(espanso.options, espanso.apps)
    if !includes.isEmpty {
        text += """

        -- Files outside this folder. One that is not on this Mac is left out.
        for _, path in ipairs { \(includes.joined(separator: ", ")) } do
          local file = io.open(path)
          if file then
            file:close()
            dofile(path)
          end
        end

        """
    }
    plan.files.insert(.init(url: config.deletingLastPathComponent().appendingPathComponent("expand.lua"), text: text + body, matches: count), at: 0)
    if writer.usesFolder { plan.problems.append("some matches use files in \(root): keep that folder") }

    let current = (try? String(contentsOf: config, encoding: .utf8)) ?? ""
    let isLoaded = current.split(separator: "\n").contains { line in
        !line.drop(while: \.isWhitespace).hasPrefix("--") && line.firstMatch(of: /require\s*\(?\s*["']expand["']/) != nil
    }
    if !isLoaded { plan.initLine = loadLine }
    return plan
}

extension EspansoMigration {
    /// Writes the files, adds the line to `init.lua` and loads the config to check it. When something fails, every file is as it was.
    /// Without `force` it replaces no file.
    public func apply(config: URL, force: Bool) throws {
        guard FileManager.default.fileExists(atPath: config.path) else { throw ConfigError(message: "there is no config file at \(config.path)") }
        if !force, let there = files.first(where: { FileManager.default.fileExists(atPath: $0.url.path) }) {
            throw ConfigError(message: "\(there.url.path) exists already")
        }
        // An error of the config of today is not an error of the migration.
        if case .failure(let error) = checkConfig(at: config) { throw ConfigError(message: "the config has an error now: \(error.message)") }

        // A write that replaces the file would turn a link into a file.
        let start = config.resolvingSymlinksInPath()
        var writes = files.map { (url: $0.url.resolvingSymlinksInPath(), text: $0.text) }
        if let initLine {
            let current = try String(contentsOf: start, encoding: .utf8)
            writes.append((start, current + (current.hasSuffix("\n") ? "" : "\n") + "\n-- Text expansions.\n\(initLine)\n"))
        }
        let before = writes.map { ($0.url, try? Data(contentsOf: $0.url)) }
        do {
            for (url, text) in writes { try Data(text.utf8).write(to: url, options: .atomic) }
            if case .failure(let error) = checkConfig(at: config) { throw error }
        } catch {
            for (url, data) in before {
                if let data { try? data.write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }
            }
            throw error
        }
    }
}

/// Writes matches as calls of `wm.expand`.
struct LuaWriter {
    /// The Espanso folder. A match that names a file in it gets the whole path.
    let folder: String
    let home: String
    private(set) var usesFolder = false

    init(folder: String, home: String) {
        self.folder = folder
        self.home = home
    }

    static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            // Three digits: a digit that follows is not part of the code.
            case _ where scalar.value < 32 || scalar.value == 127: out += String(format: "\\%03d", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// A path as Lua, without the name of the user in it.
    func path(_ path: String) -> String {
        path.hasPrefix(home + "/") ? "os.getenv(\"HOME\") .. " + Self.quote(String(path.dropFirst(home.count))) : Self.quote(path)
    }

    private func table(_ items: [(String, String)]) -> String { "{ " + items.map { "\($0) = \($1)" }.joined(separator: ", ") + " }" }
    private func list(_ items: [String]) -> String { items.isEmpty ? "{}" : "{ " + items.joined(separator: ", ") + " }" }
    private func texts(_ items: [String]) -> String { list(items.map(Self.quote)) }

    // MARK: Options

    func options(_ options: ExpandOptions, _ apps: [ExpandAppRule]) -> String {
        let normal = ExpandOptions()
        var items: [(String, String)] = []
        func add<T: Equatable>(_ key: String, _ path: KeyPath<ExpandOptions, T>, _ text: (T) -> String) {
            if options[keyPath: path] != normal[keyPath: path] { items.append((key, text(options[keyPath: path]))) }
        }
        add("enabled", \.enabled) { String($0) }
        add("backend", \.backend) { Self.quote($0.rawValue) }
        add("clipboard_threshold", \.clipboardThreshold) { String($0) }
        add("preserve_clipboard", \.preserveClipboard) { String($0) }
        add("undo_backspace", \.undoBackspace) { String($0) }
        for (key, path) in expandDelays { add(key, path) { LuaValue.number(($0 * 1_000_000).rounded() / 1000).scalarText ?? "0" } }
        add("word_separators", \.wordSeparators) { texts($0.map(String.init).sorted()) }
        add("max_regex_buffer_size", \.regexBuffer) { String($0) }
        if !apps.isEmpty {
            items.append(("apps", list(apps.map { rule in
                table([("app", rule.app.map(Self.quote)), ("title", rule.title.map(Self.quote)), ("enabled", rule.enabled.map { String($0) }),
                       ("backend", rule.backend.map { Self.quote($0.rawValue) }), ("clipboard_threshold", rule.clipboardThreshold.map { String($0) })]
                    .compactMap { key, value in value.map { (key, $0) } })
            })))
        }
        return items.isEmpty ? "" : "\nwm.config { expand = \(table(items)) }\n"
    }

    // MARK: Matches

    mutating func match(_ match: ExpandMatch) -> String {
        var options: [(String, String)] = []
        if !match.vars.isEmpty { options.append(("vars", "{\n" + match.vars.map { "    \(variable($0)),\n" }.joined() + "  }")) }
        if match.leftWord, match.rightWord { options.append(("word", "true")) } else {
            if match.leftWord { options.append(("left_word", "true")) }
            if match.rightWord { options.append(("right_word", "true")) }
        }
        if match.propagateCase { options.append(("propagate_case", "true")) }
        if match.uppercaseStyle != .uppercase { options.append(("uppercase_style", Self.quote(match.uppercaseStyle.rawValue))) }
        if let backend = match.backend { options.append(("force_mode", backend == .clipboard ? "\"clipboard\"" : "\"keys\"")) }
        if let label = match.label { options.append(("label", Self.quote(label))) }
        if !match.searchTerms.isEmpty { options.append(("search_terms", texts(match.searchTerms))) }

        let content: (key: String, text: String) = switch match.content {
        case .text(let text): ("replace", text)
        case .html(let text): ("html", text)
        case .markdown(let text): ("markdown", text)
        case .image(let path): ("image_path", placed(path, home: "~"))
        case .function: ("replace", "")
        }
        if match.vars.isEmpty, match.triggers.count == 1, match.regex == nil, content.key == "replace" {
            let words = [match.triggers[0], content.text].map(Self.quote) + (options.isEmpty ? [] : [table(options)])
            return "wm.expand(\(words.joined(separator: ", ")))\n"
        }
        let trigger = match.regex.map { ("regex", Self.quote($0)) }
            ?? (match.triggers.count == 1 ? ("trigger", Self.quote(match.triggers[0])) : ("triggers", texts(match.triggers)))
        let lines = [trigger, (content.key, Self.quote(content.text))] + options
        return "wm.expand {\n" + lines.map { "  \($0) = \($1),\n" }.joined() + "}\n"
    }

    private mutating func variable(_ variable: ExpandVar) -> String {
        let type: String
        var params: [(String, String)] = []
        switch variable.kind {
        case .date(let format, let offset, let locale, let zone):
            type = "date"
            params = [("format", Self.quote(format))]
            if offset != 0 { params.append(("offset", LuaValue.number(offset).scalarText ?? "0")) }
            if let locale { params.append(("locale", Self.quote(locale))) }
            if let zone { params.append(("tz", Self.quote(zone))) }
        case .shell(let command, let shell, let trim):
            type = "shell"
            // `$ESPANSO_N` and `${ESPANSO_N}` have the name of wm now.
            let text = placed(command, home: "$HOME").replacing(/\$(\{?)ESPANSO_/) { "$\($0.1)WM_VAR_" }
            params = [("cmd", Self.quote(text))]
            if let shell { params.append(("shell", Self.quote(shell))) }
            if !trim { params.append(("trim", "false")) }
        case .script(let arguments, let trim):
            type = "script"
            params = [("args", texts(arguments.map { inFolder(placed($0, home: "~")) }))]
            if !trim { params.append(("trim", "false")) }
        case .clipboard: type = "clipboard"
        case .random(let choices):
            type = "random"
            params = [("choices", texts(choices))]
        case .choice(let choices):
            type = "choice"
            params = [("values", list(choices.map { $0.id == $0.label ? Self.quote($0.id) : table([("id", Self.quote($0.id)), ("label", Self.quote($0.label))]) }))]
        case .echo(let text):
            type = "echo"
            params = [("echo", Self.quote(text))]
        case .match(let trigger):
            type = "match"
            params = [("trigger", Self.quote(trigger))]
        case .form(let layout, let fields):
            type = "form"
            params = [("layout", Self.quote(layout))]
            let named = fields.sorted { $0.key < $1.key }.map { ("[\(Self.quote($0.key))]", field($0.value)) }
            if !named.isEmpty { params.append(("fields", table(named))) }
        }
        var items = [("name", Self.quote(variable.name)), ("type", Self.quote(type))]
        if !params.isEmpty { items.append(("params", table(params))) }
        if !variable.injects { items.append(("inject_vars", "false")) }
        if !variable.dependsOn.isEmpty { items.append(("depends_on", texts(variable.dependsOn))) }
        return table(items)
    }

    private func field(_ field: ExpandField) -> String {
        var items: [(String, String)] = []
        switch field.kind {
        case .text(let multiline): if multiline { items.append(("multiline", "true")) }
        case .choice(let options): items = [("type", "\"choice\""), ("values", texts(options))]
        }
        if !field.initial.isEmpty { items.append(("default", Self.quote(field.initial))) }
        return items.isEmpty ? "{}" : table(items)
    }

    /// The names that Espanso puts folders in the place of.
    private mutating func placed(_ text: String, home short: String) -> String {
        let root = folder.hasPrefix(home + "/") ? short + folder.dropFirst(home.count) : folder
        let out = text.replacing("%PACKAGES%", with: root + "/match/packages").replacing("%CONFIG%", with: root).replacing("$CONFIG", with: root)
        if out != text { usesFolder = true }
        return out.replacing("%HOME%", with: short)
    }

    /// Espanso runs a script in its folder: `scripts/a.py` is a file there.
    private mutating func inFolder(_ argument: String) -> String {
        guard !argument.isEmpty, !argument.hasPrefix("/"), !argument.hasPrefix("~"), FileManager.default.fileExists(atPath: folder + "/" + argument) else { return argument }
        return placed("%CONFIG%/" + argument, home: "~")
    }
}
