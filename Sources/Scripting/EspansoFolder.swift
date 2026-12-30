import Core
import Foundation

/// What wm reads from a config folder of Espanso. A mistake in a file skips only that part, and `problems` says so.
struct EspansoFolder {
    struct File: Equatable {
        var path: String
        /// With the global variables that they use in their own list: wm has no global variables.
        var matches: [ExpandMatch]
    }

    /// The match files that work in every app, the first one first.
    var files: [File] = []
    var options = ExpandOptions()
    var apps: [ExpandAppRule] = []
    var problems: [String] = []
}

/// The folder that Espanso itself uses.
public func defaultEspansoFolder() -> URL {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let folders = [ProcessInfo.processInfo.environment["ESPANSO_CONFIG_DIR"].map { URL(fileURLWithPath: $0) },
                   home.appendingPathComponent(".config/espanso"), home.appendingPathComponent("Library/Application Support/espanso")]
    return folders.compactMap(\.self).first { FileManager.default.fileExists(atPath: $0.path) } ?? home.appendingPathComponent(".config/espanso")
}

func readEspanso(folder: URL) throws -> EspansoFolder {
    var reader = EspansoReader(folder: folder.resolvingSymlinksInPath())
    return try reader.read()
}

/// The matches of the `match` folder next to the config file: the YAML files of Espanso, read at each load. A mistake is an error, as
/// in the other files of the config.
public func readMatchFolder(nextTo configURL: URL) throws -> [MatchFile] {
    let folder = configURL.deletingLastPathComponent().resolvingSymlinksInPath()
    guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("match").path) else { return [] }
    var reader = EspansoReader(folder: folder)
    return try reader.readMatches()
}

/// What a change outside the config folder must reload: the files that the `match` folder imports or links to, and the linked folders.
/// The paths have no links. A file with a mistake is in the list too, so that its fix is seen.
public func outsideMatchPaths(nextTo configURL: URL) -> Set<String> {
    let folder = configURL.deletingLastPathComponent().resolvingSymlinksInPath()
    var reader = EspansoReader(folder: folder)
    let match = folder.path + "/match"
    var paths: Set<String> = []
    for file in reader.readPaths() + [match] {
        let url = URL(fileURLWithPath: file), real = url.resolvingSymlinksInPath()
        guard !real.path.hasPrefix(folder.path + "/") else { continue }
        paths.insert(real.path)
        // A new file in a linked folder counts. The folder of an imported file is not ours: it can be the home folder.
        if file.hasPrefix(match + "/"), !url.deletingLastPathComponent().resolvingSymlinksInPath().path.hasPrefix(folder.path + "/") {
            paths.insert(real.deletingLastPathComponent().path)
        }
    }
    return paths
}

/// A YAML file with matches, read from the `match` folder or imported by a file there.
public struct MatchFile: Equatable, Sendable {
    public var path: String
    public var matches: [ExpandMatch]
}

/// Puts `root` in the place of the names that Espanso has for its folders.
func placedFolders(_ text: String, root: String) -> String {
    text.replacing("%PACKAGES%", with: root + "/match/packages").replacing("%CONFIG%", with: root).replacing("$CONFIG", with: root)
}

/// Espanso runs a script in its folder: `scripts/a.py` is a file there.
func isFile(_ argument: String, in folder: String) -> Bool {
    !argument.isEmpty && !argument.hasPrefix("/") && !argument.hasPrefix("~") && FileManager.default.fileExists(atPath: folder + "/" + argument)
}

/// Options of Espanso that wm answers in another way. `off` is what wm does anyway.
private let replacedOptions = [
    "toggle_key": "bind `expand toggle` to a key", "search_shortcut": "bind `expand search` to a key",
    "search_trigger": "bind `expand search` to a key", "paste_shortcut": "wm pastes with Cmd-V",
]

private struct EspansoReader {
    private struct ParsedFile {
        var matches: [ExpandMatch] = []
        var globals: [ExpandVar] = []
        var imports: [String] = []
    }

    let folder: URL
    private var result = EspansoFolder()
    private var files: [String: ParsedFile] = [:]

    init(folder: URL) { self.folder = folder }

    mutating func read() throws -> EspansoFolder {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("match").path) else {
            throw ConfigError(message: "\(folder.path) is not a config folder of Espanso: it has no 'match' folder")
        }
        let config = folder.appendingPathComponent("config")
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: config.path)) ?? []).sorted()
            .filter { ["yml", "yaml"].contains(($0 as NSString).pathExtension) && !$0.hasPrefix("_") }
        let baseName = names.first { $0.hasPrefix("default.") }
        let base = baseName.map { table(at: config.appendingPathComponent($0).path) } ?? [:]
        let basePaths = allPaths(base)
        do { result.options = try options(base, owner: "config/\(baseName ?? "default.yml")") } catch { result.problems.append("\(error)") }
        addFiles(basePaths)
        for name in names where !name.hasPrefix("default.") { addApp(name, table(at: config.appendingPathComponent(name).path), base, basePaths) }
        return result
    }

    /// The matches alone, with whole paths. The options are those of `wm.config`, so the `config` folder is not read.
    mutating func readMatches() throws -> [MatchFile] {
        addFiles(allPaths([:]))
        guard result.problems.isEmpty else { throw ConfigError(message: result.problems.joined(separator: "\n")) }
        return result.files.map { MatchFile(path: $0.path, matches: $0.matches.map(placed)) }
    }

    /// Every file that `readMatches` reads.
    mutating func readPaths() -> [String] { allPaths([:]) }

    private mutating func addFiles(_ paths: [String]) {
        let globals = paths.flatMap { load($0).globals }
        for path in paths {
            let matches = load(path).matches.map { match in
                var match = match
                match.add(shared: globals)
                return match
            }
            if !matches.isEmpty { result.files.append(.init(path: path, matches: matches)) }
        }
    }

    private func placed(_ match: ExpandMatch) -> ExpandMatch {
        func place(_ text: String) -> String {
            placedFolders(text, root: folder.path).replacing("%HOME%", with: FileManager.default.homeDirectoryForCurrentUser.path)
        }
        var match = match
        if case .image(let path) = match.content { match.content = .image(place(path)) }
        match.vars = match.vars.map { variable in
            var variable = variable
            switch variable.kind {
            case .shell(let command, let shell, let trim): variable.kind = .shell(command: place(command), shell: shell, trim: trim)
            case .script(let arguments, let trim):
                let whole = arguments.map(place).map { isFile($0, in: folder.path) ? folder.path + "/" + $0 : $0 }
                variable.kind = .script(arguments: whole, trim: trim)
            default: break
            }
            return variable
        }
        return match
    }

    /// The path as the user knows it: inside the folder, or whole.
    private func label(_ path: String) -> String {
        path.hasPrefix(folder.path + "/") ? String(path.dropFirst(folder.path.count + 1)) : path
    }

    private mutating func table(at path: String) -> [String: LuaValue] {
        do {
            switch try parseYaml(String(contentsOfFile: path, encoding: .utf8)) {
            case .table(let table): return table
            case .nil: return [:]
            default: throw ConfigError(message: "the file must be a map")
            }
        } catch let error as ConfigError {
            result.problems.append("\(label(path)): \(error.message)")
        } catch {
            result.problems.append("\(label(path)): cannot be read")
        }
        return [:]
    }

    // MARK: Options

    /// `enable` and `Clipboard` are `enabled` and `clipboard` in wm. The options that wm does not have are left out.
    private mutating func options(_ table: [String: LuaValue], owner: String) throws -> ExpandOptions {
        for (key, advice) in replacedOptions.sorted(by: { $0.key < $1.key }) {
            if let value = table[key]?.scalarText, value.lowercased() != "off" { result.problems.append("\(owner): '\(key)' is not used: \(advice)") }
        }
        var table = table
        table["enabled"] = table["enable"]
        if let backend = table["backend"]?.scalarText { table["backend"] = .string(backend.lowercased()) }
        var options = ExpandOptions()
        try parseExpandOptions(Fields(.table(table), owner: owner, allowed: Array(table.keys)), into: &options)
        return options
    }

    /// A config file for some apps.
    private mutating func addApp(_ name: String, _ own: [String: LuaValue], _ base: [String: LuaValue], _ basePaths: [String]) {
        let owner = "config/\(name)"
        if let system = own["filter_os"]?.scalarText, system.lowercased() != "macos" { return }
        let bundle = own["filter_class"]?.scalarText, path = own["filter_exec"]?.scalarText, title = own["filter_title"]?.scalarText
        guard bundle != nil || path != nil || title != nil else { return result.problems.append("\(owner): it has no filter, so Espanso does not use it") }
        if bundle != nil, path != nil { result.problems.append("\(owner): only 'filter_class' is kept, not 'filter_exec'") }
        for pattern in [bundle, path, title].compactMap(\.self) where (try? NSRegularExpression(pattern: pattern)) == nil {
            return result.problems.append("\(owner): '\(pattern)' is not a valid regular expression")
        }
        if Set(allPaths(base.merging(own) { $1 })) != Set(basePaths) {
            result.problems.append("\(owner): its own list of match files is not kept: in wm every match works in every app")
        }
        do {
            let options = try options(own, owner: owner)
            if options.enabled, !result.options.enabled { result.problems.append("\(owner): it turns Espanso on for an app only; wm is on or off for all") }
            let rule = ExpandAppRule(
                app: bundle ?? path, title: title, enabled: options.enabled ? nil : false,
                backend: own["backend"] == nil ? nil : options.backend, clipboardThreshold: own["clipboard_threshold"] == nil ? nil : options.clipboardThreshold)
            if rule.enabled != nil || rule.backend != nil || rule.clipboardThreshold != nil { result.apps.append(rule) }
        } catch { result.problems.append("\(error)") }
    }

    /// The match files of a config file, with what they import.
    private mutating func allPaths(_ table: [String: LuaValue]) -> [String] {
        var visited: Set<String> = [], order: [String] = []
        for path in matchPaths(table) { visit(path, into: &order, visited: &visited) }
        return order
    }

    // MARK: Matches

    /// The match files of a config file: the ones of `match/` whose name does not start with `_`, then what the options add and take away.
    private mutating func matchPaths(_ table: [String: LuaValue]) -> [String] {
        func patterns(_ keys: [String]) -> [String] {
            keys.flatMap { key -> [String] in
                guard case .array(let items)? = table[key] else { return [] }
                return items.compactMap(\.scalarText)
            }
        }
        var includes = patterns(["includes", "extra_includes"])
        if table["use_standard_includes"] != .bool(false) { includes += ["../match/**/[!_]*.yml", "../match/**/[!_]*.yaml"] }
        let excluded = Set(patterns(["excludes", "extra_excludes"]).flatMap(paths(matching:)))
        var seen: Set<String> = []
        return includes.flatMap(paths(matching:)).filter { !excluded.contains($0) && seen.insert($0).inserted }.sorted()
    }

    /// The files that a pattern with `*`, `**`, `?` and `[...]` names. It is relative to the `config` folder.
    private func paths(matching pattern: String) -> [String] {
        let full = absolute(pattern, from: folder.appendingPathComponent("config"))
        let isGlob = { (part: Substring) in part.contains { "*?[".contains($0) } }
        let parts = full.split(separator: "/", omittingEmptySubsequences: false)
        guard let first = parts.firstIndex(where: isGlob) else { return FileManager.default.fileExists(atPath: full) ? [full] : [] }
        var regex = NSRegularExpression.escapedPattern(for: parts[..<first].joined(separator: "/"))
        for part in parts[first...] {
            regex += part == "**" ? "(?:/[^/]+)*" : "/" + translate(part)
        }
        return files(in: parts[..<first].joined(separator: "/"), depth: 0).filter { $0.range(of: "^\(regex)$", options: .regularExpression) != nil }
    }

    private func translate(_ part: Substring) -> String {
        var out = "", rest = part
        while let character = rest.first {
            if character == "[", let end = rest.dropFirst(2).firstIndex(of: "]") {
                let inner = rest[rest.index(after: rest.startIndex)..<end].replacing("\\", with: "\\\\").replacing("[", with: "\\[")
                out += "[" + (inner.hasPrefix("!") ? "^" + inner.dropFirst() : String(inner)) + "]"
                rest = rest[rest.index(after: end)...]
                continue
            }
            out += character == "*" ? "[^/]*" : character == "?" ? "[^/]" : NSRegularExpression.escapedPattern(for: String(character))
            rest = rest.dropFirst()
        }
        return out
    }

    private func files(in directory: String, depth: Int) -> [String] {
        // A link to a folder above this one would never end.
        guard depth < 12, let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return [] }
        return names.sorted().flatMap { name -> [String] in
            let path = directory + "/" + name
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return [] }
            return isDirectory.boolValue ? files(in: path, depth: depth + 1) : [path]
        }
    }

    private func absolute(_ path: String, from directory: URL) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        return (expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : directory.appendingPathComponent(expanded)).standardizedFileURL.path
    }

    private mutating func visit(_ path: String, into order: inout [String], visited: inout Set<String>) {
        guard visited.insert(path).inserted else { return }
        order.append(path)
        for path in load(path).imports { visit(path, into: &order, visited: &visited) }
    }

    private mutating func load(_ path: String) -> ParsedFile {
        if let known = files[path] { return known }
        let table = table(at: path)
        let label = label(path)
        var file = ParsedFile()
        var notes: [String] = []
        func list(_ key: String) -> [LuaValue] {
            switch table[key] {
            case nil: return []
            case .array(let items)?: return items
            default:
                notes.append("\(label): '\(key)' must be a list")
                return []
            }
        }
        for item in list("imports").compactMap(\.scalarText) {
            let target = absolute(item, from: URL(fileURLWithPath: path).deletingLastPathComponent())
            if FileManager.default.fileExists(atPath: target) {
                file.imports.append(target)
            } else {
                notes.append("\(label): there is no file \(item) to import")
            }
        }
        for item in list("global_vars") {
            do { if let variable = try parseExpandVar(item, owner: label) { file.globals.append(variable) } } catch { notes.append("\(error)") }
        }
        for item in list("matches") {
            do { file.matches.append(try parseExpandMatch(item, owner: label) { notes.append($0) }) } catch { notes.append("\(error)") }
        }
        result.problems += notes
        files[path] = file
        return file
    }
}
