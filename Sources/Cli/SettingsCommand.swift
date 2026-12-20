import Common
import Foundation
import Scripting

// `wm config show|get|set|reset|path`, `wm rules` and `wm workspaces list|assign|launch|clear`: they read and write
// settings.toml, next to the config file, and need no daemon. The daemon loads the file again when it changes.

private func settingsFile() -> URL { settingsURL(for: defaultConfigURL()) }

/// The text of settings.toml, or `nil` when there is no file.
private func settingsText() -> String? {
    let url = settingsFile()
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    do { return try String(contentsOf: url, encoding: .utf8) } catch { die("cannot read \(url.path): \(error.localizedDescription)") }
}

private func save(_ text: String) {
    do { try writeSettings(text, to: settingsFile()) } catch let error as ConfigError {
        die(error.message)
    } catch {
        die("cannot write \(settingsFile().path): \(error.localizedDescription)")
    }
}

/// Runs `body`, and stops with the message of a `ConfigError`.
private func attempt<T>(_ body: () throws -> T) -> T {
    do { return try body() } catch let error as ConfigError { die(error.message) } catch { die("\(error)") }
}

private func printJSON(_ object: Any) {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("null".utf8)
    print(String(decoding: data, as: UTF8.self))
}

/// What the config files set. The daemon is not asked: init.lua runs in a fresh Lua state, as `wm config check` does. When it
/// does not load, only settings.toml is read, and the second value says why.
private func loadedProvenance() -> (provenance: ConfigProvenance, problem: String?) {
    let config = defaultConfigURL()
    if FileManager.default.fileExists(atPath: config.path) {
        do { return (try LuaHost(bridge: NoopBridge()).load(configURL: config).provenance, nil) } catch let error as ConfigError {
            return (fileOnlyProvenance(), error.message)
        } catch {
            return (fileOnlyProvenance(), "\(error)")
        }
    }
    return (fileOnlyProvenance(), nil)
}

private func fileOnlyProvenance() -> ConfigProvenance {
    var provenance = ConfigProvenance()
    provenance.file = attempt { try readSettings(at: settingsFile()).config }
    return provenance
}

private func settingRows(_ entries: [SettingsCommands.Entry]) -> String {
    renderTable(["setting", "value", "from"], entries.map { [$0.key, displayText($0.value), $0.source] })
}

private func settingJSON(_ entries: [SettingsCommands.Entry]) -> [[String: Any]] {
    entries.map { ["key": $0.key, "value": $0.value.jsonObject, "source": $0.source] }
}

func runConfigCommand(_ words: [String]) -> Never {
    let flags = Set(words.filter { $0.hasPrefix("--") })
    let rest = words.filter { !$0.hasPrefix("--") }
    func allow(_ allowed: Set<String>, usage: String) {
        if let unknown = flags.subtracting(allowed).sorted().first { die("unknown option \(unknown)", hint: "usage: \(usage)", code: 2) }
    }
    switch rest.first {
    case "path":
        guard rest.count == 1, flags.isEmpty else { die("path takes no argument", hint: "usage: wm config path", code: 2) }
        print(settingsFile().path)
    case "show":
        allow(["--json"], usage: "wm config show [--json]")
        guard rest.count == 1 else { die("show takes no argument", hint: "usage: wm config show [--json]", code: 2) }
        let (provenance, problem) = loadedProvenance()
        if let problem { printError("warn: init.lua does not load, so only settings.toml is read: \(problem)\n") }
        let entries = SettingsCommands.entries(provenance)
        if flags.contains("--json") {
            printJSON(settingJSON(entries))
        } else if entries.isEmpty {
            print("no setting is set: wm uses its defaults (`wm config set <key> <value>` saves one in \(settingsFile().path))")
        } else {
            print(settingRows(entries), terminator: "")
        }
    case "get":
        allow(["--json"], usage: "wm config get <key> [--json]")
        guard rest.count == 2 else { die("get needs a setting name", hint: "usage: wm config get <key> [--json]", code: 2) }
        let key = rest[1]
        _ = attempt { try settingsKeyPath(key) }
        let (provenance, problem) = loadedProvenance()
        if let problem { printError("warn: init.lua does not load, so only settings.toml is read: \(problem)\n") }
        let found = SettingsCommands.entries(provenance).filter { $0.key == key || $0.key.hasPrefix(key + ".") }
        guard !found.isEmpty else {
            die("\(key) is not set", hint: "wm uses its default; `wm config set \(key) <value>` saves a value in \(settingsFile().path)")
        }
        if flags.contains("--json") {
            if found.count == 1, found[0].key == key { printJSON(settingJSON(found)[0]) } else { printJSON(settingJSON(found)) }
        } else if found.count == 1, found[0].key == key {
            print(displayText(found[0].value))
        } else {
            print(settingRows(found), terminator: "")
        }
    case "set":
        allow([], usage: "wm config set <key> <value>")
        guard rest.count >= 3 else { die("set needs a setting name and a value", hint: "usage: wm config set <key> <value>", code: 2) }
        let key = rest[1]
        let value = rest.dropFirst(2).joined(separator: " ")
        let text = attempt { try SettingsCommands.configSet(settingsText() ?? settingsFileHeader, key: key, value: value) }
        save(text)
        print("\(key) = \(value) (\(settingsFile().path))")
        let lua = loadedProvenance().provenance.luaKeys
        if lua.contains(where: { $0 == key || $0.hasPrefix(key + ".") || key.hasPrefix($0 + ".") }) {
            printError("warn: init.lua sets \(key) too, and it wins over settings.toml\n")
        }
    case "reset":
        allow([], usage: "wm config reset <key>")
        guard rest.count == 2 else { die("reset needs a setting name", hint: "usage: wm config reset <key>", code: 2) }
        let key = rest[1]
        let (text, removed) = attempt { try SettingsCommands.configReset(settingsText() ?? "", key: key) }
        if removed.isEmpty {
            let lua = loadedProvenance().provenance.luaKeys
            let why = lua.contains(where: { $0 == key || $0.hasPrefix(key + ".") }) ? ": init.lua sets it, and `wm config reset` does not change init.lua" : ""
            print("\(key) is not set in \(settingsFile().path)\(why)")
        } else {
            save(text)
            for item in removed { print("removed \(item)") }
        }
    default:
        die("expected check, show, get, set, reset or path", hint: "usage: wm config <check|show|get|set|reset|path>", code: 2)
    }
    exit(0)
}

func runRulesCommand(_ words: [String]) -> Never {
    let usage = "wm rules <list|add|remove>"
    switch words.first {
    case "list":
        let flags = Set(words.dropFirst())
        if let unknown = flags.subtracting(["--json"]).sorted().first { die("unknown option \(unknown)", hint: "usage: wm rules list [--json]", code: 2) }
        let rules = attempt { try readSettings(at: settingsFile()).rules }
        if flags.contains("--json") {
            printJSON(rules.enumerated().map { ["number": $0.offset + 1, "rule": $0.element.spec.jsonObject] as [String: Any] })
        } else if rules.isEmpty {
            print("settings.toml has no rules (`wm rules add --app <app> --workspace <w>` saves one)")
        } else {
            let rows = rules.enumerated().map { index, rule -> [String] in
                let text = SettingsCommands.describe(rule: rule.spec)
                return [String(index + 1), text.match, text.actions]
            }
            print(renderTable(["#", "match", "does"], rows), terminator: "")
        }
    case "add":
        let entries = attempt { try SettingsCommands.ruleEntries(Array(words.dropFirst())) }
        let result = attempt { try SettingsCommands.addRule(settingsText() ?? settingsFileHeader, entries: entries) }
        save(result.text)
        print("\(result.updated ? "changed" : "added") rule \(result.number)")
    case "remove":
        let rest = Array(words.dropFirst())
        if rest.first == "--app" {
            guard rest.count == 2 else { die("--app needs an app", hint: "usage: wm rules remove --app <app>", code: 2) }
            let result = attempt { try SettingsCommands.removeRules(settingsText() ?? "", app: rest[1]) }
            guard result.removed > 0 else { die("settings.toml has no rule for \(rest[1])", hint: "`wm rules list` shows the rules") }
            save(result.text)
            print("removed \(result.removed) rule\(result.removed == 1 ? "" : "s")")
        } else {
            guard rest.count == 1, let number = Int(rest[0]) else {
                die("remove needs the number of a rule, or --app <app>", hint: "usage: wm rules remove <number> | --app <app>", code: 2)
            }
            save(attempt { try SettingsCommands.removeRule(settingsText() ?? "", number: number) })
            print("removed rule \(number)")
        }
    default:
        die("expected list, add or remove", hint: "usage: \(usage)", code: 2)
    }
    exit(0)
}

func runWorkspacesCommand(_ words: [String]) -> Never {
    let usage = "wm workspaces <list|assign|launch|clear>"
    switch words.first {
    case "list":
        let flags = Set(words.dropFirst())
        if let unknown = flags.subtracting(["--json"]).sorted().first { die("unknown option \(unknown)", hint: "usage: wm workspaces list [--json]", code: 2) }
        let workspaces = attempt { try readSettings(at: settingsFile()).workspaces }
        if flags.contains("--json") {
            printJSON(workspaces.map { ["name": $0.name, "workspace": $0.spec.jsonObject] as [String: Any] })
        } else if workspaces.isEmpty {
            print("settings.toml has no workspaces (`wm workspaces assign <name> <monitor>` saves one)")
        } else {
            let rows = workspaces.map { workspace -> [String] in
                guard case .table(let table) = workspace.spec else { return [workspace.name, "", "", ""] }
                func text(_ key: String) -> String { table[key].map { displayText($0) } ?? "" }
                return [workspace.name, text("monitor"), text("layout"), text("launch")]
            }
            print(renderTable(["workspace", "monitor", "layout", "launch"], rows), terminator: "")
        }
    case "assign":
        guard words.count >= 3 else { die("assign needs a workspace and a monitor", hint: "usage: wm workspaces assign <name> <monitor>", code: 2) }
        let name = words[1]
        let value = attempt { try settingsValue(fromText: words.dropFirst(2).joined(separator: " ")) }
        save(attempt { try SettingsCommands.setWorkspace(settingsText() ?? settingsFileHeader, name: name, key: "monitor", value: value) })
        print("workspace \(name) opens on \(words.dropFirst(2).joined(separator: " "))")
    case "launch":
        let rest = Array(words.dropFirst())
        let clear = rest.contains("--clear")
        let names = rest.filter { $0 != "--clear" }
        if let unknown = names.first(where: { $0.hasPrefix("--") }) { die("unknown option \(unknown)", hint: "usage: wm workspaces launch <name> <app>... | --clear", code: 2) }
        guard let name = names.first, clear ? names.count == 1 : names.count >= 2 else {
            die("launch needs a workspace and apps, or --clear", hint: "usage: wm workspaces launch <name> <app>... | <name> --clear", code: 2)
        }
        let value: SettingsValue? = clear ? nil : .list(names.dropFirst().map { .string($0) })
        save(attempt { try SettingsCommands.setWorkspace(settingsText() ?? settingsFileHeader, name: name, key: "launch", value: value) })
        print(clear ? "workspace \(name) starts no apps" : "workspace \(name) starts \(names.dropFirst().joined(separator: ", "))")
    case "clear":
        guard words.count == 2 else { die("clear needs a workspace", hint: "usage: wm workspaces clear <name>", code: 2) }
        let result = attempt { try SettingsCommands.clearWorkspace(settingsText() ?? "", name: words[1]) }
        guard result.found else { die("settings.toml has no workspace \(words[1])", hint: "`wm workspaces list` shows them") }
        save(result.text)
        print("removed workspace \(words[1]) from settings.toml")
    default:
        die("expected list, assign, launch or clear", hint: "usage: \(usage)", code: 2)
    }
    exit(0)
}
