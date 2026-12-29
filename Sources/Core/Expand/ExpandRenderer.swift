import Foundation

/// What a shell or script variable runs. `environment` has `WM_VAR_<NAME>` for each variable before it.
public struct ExpandProcess: Sendable, Equatable {
    public enum Program: Sendable, Equatable {
        case shell(command: String, shell: String?)
        case script([String])
    }

    public var program: Program
    public var environment: [String: String]
}

/// What the function of a `wm.expand` gets.
public struct ExpandCall: Sendable, Equatable {
    public var trigger: String
    public var values: [String: ExpandValue]
}

public struct ExpandCancelled: Error {}

/// What the renderer asks the app for. `form` and `choose` answer `nil` when the user cancels.
public struct ExpandSources {
    public var clipboard: @MainActor () async -> String = { "" }
    public var run: @MainActor (ExpandProcess) async throws -> String = { _ in "" }
    public var form: @MainActor (_ layout: String, _ fields: [String: ExpandField]) async -> [String: String]? = { _, _ in nil }
    public var choose: @MainActor ([ExpandChoice]) async -> String? = { _ in nil }
    public var call: @MainActor (_ function: Int, ExpandCall) async throws -> ExpandContent? = { _, _ in nil }
    /// A text from the clipboard history: 1 is the one before the last. `nil`: there is none.
    public var copied: @MainActor (_ offset: Int) throws -> String? = { _ in nil }
    public var selection: @MainActor () async -> String? = { nil }
    /// The path of the file in front.
    public var document: @MainActor () async -> String? = { nil }
    public var now: @MainActor () -> Date = { Date() }
    public init() {}
}

/// Turns a match into what goes in the app: gets the value of each variable, in order, and puts them in the text.
@MainActor
public struct ExpandRenderer {
    private let matches: [ExpandMatch]
    private let sources: ExpandSources

    /// `matches`: every match, for variables of type `match`.
    public init(matches: [ExpandMatch], sources: ExpandSources) {
        self.matches = matches
        self.sources = sources
    }

    /// `nil`: a Lua function returned nothing. Throws `ExpandCancelled` when the user cancels a form or a list.
    public func render(_ match: ExpandMatch, trigger: String, captures: [String: String] = [:], letterCase: ExpandHit.Case = .asWritten) async throws -> ExpandContent? {
        guard let content = try await render(match, trigger: trigger, captures: captures, depth: 0) else { return nil }
        guard case .text(let text) = content else { return content }
        return .text(ExpandTemplate.apply(letterCase, style: match.uppercaseStyle, to: text))
    }

    private func render(_ match: ExpandMatch, trigger: String, captures: [String: String], depth: Int) async throws -> ExpandContent? {
        guard depth < 10 else { throw ExpandError("'\(match.name)' uses itself through other matches") }
        var values = captures.mapValues(ExpandValue.text)
        for variable in match.vars { try await resolve(variable, of: match, into: &values, waiting: [], depth: depth) }
        if case .function(let id) = match.content {
            return try await sources.call(id, ExpandCall(trigger: trigger, values: values))
        }
        guard let template = match.content.template else { return match.content }
        return match.content.with(template: try await text(template, of: match, values, depth: depth))
    }

    // MARK: Placeholders

    private func text(_ template: String, of match: ExpandMatch, _ values: [String: ExpandValue], depth: Int) async throws -> String {
        let snippet = ExpandSnippet(template, syntax: match.syntax)
        var filling = Filling(values: values, syntax: match.syntax, now: sources.now(), depth: depth)
        // Only the first place counts, and only plain text has one.
        if case .text = match.content { filling.hasCursor = !template.contains("$|$") }
        let asked = snippet.fields
        if !asked.isEmpty {
            var rows: [String] = [], fields: [String: ExpandField] = [:]
            for (index, item) in asked.enumerated() {
                var quiet = filling
                quiet.hasCursor = false
                let initial = try await text(item.initial, &quiet)
                let options = item.field.options
                let name = item.field.label ?? initial.split(separator: "\n").first.map { String($0.prefix(30)) } ?? String(index + 1)
                fields[item.field.key] = ExpandField(
                    kind: options.isEmpty ? .text(multiline: initial.contains("\n")) : .choice(options), initial: initial, label: name)
                rows.append("\(name.replacing("[[", with: "\\[\\[")): [[\(item.field.key)]]")
            }
            guard let answers = await sources.form(rows.joined(separator: "\n"), fields) else { throw ExpandCancelled() }
            filling.answers = answers
        }
        return try await text(snippet.parts, &filling)
    }

    private struct Filling {
        let values: [String: ExpandValue]
        let syntax: ExpandSyntax
        let now: Date
        let depth: Int
        var answers: [String: String] = [:]
        /// Whether the place of the cursor is still to come.
        var hasCursor = false
    }

    private func text(_ parts: [ExpandSnippet.Part], _ filling: inout Filling) async throws -> String {
        var out = ""
        for part in parts {
            switch part {
            case .text(let text): out += try ExpandTemplate.fill(text, filling.values, syntax: filling.syntax)
            case .cursor:
                if filling.hasCursor { out += "$|$" }
                filling.hasCursor = false
            case .value(let source, let fallback, let changes):
                var found = try await value(source, filling)
                if found == nil { found = try await text(fallback, &filling) }
                out += changes.reduce(found ?? "") { $1.apply(to: $0) }
            }
        }
        return out
    }

    /// `nil`: there is no value, so the default counts.
    private func value(_ source: ExpandSnippet.Source, _ filling: Filling) async throws -> String? {
        let found: String?
        switch source {
        // An empty answer is an answer.
        case .field(let field): return filling.answers[field.key]
        case .clipboard(let offset): found = offset == 0 ? await sources.clipboard() : try sources.copied(offset)
        case .selection: found = await sources.selection()
        case .uuid: found = UUID().uuidString.lowercased()
        case .zone: found = TimeZone.current.identifier
        case .random(let radix):
            let digits = (0..<6).map { _ in String(Int.random(in: 0..<radix), radix: radix) }
            found = digits.joined()
        case .date(let moment): found = moment.text(filling.now)
        case .seconds(let scale): found = String(Int((filling.now.timeIntervalSince1970 * scale).rounded(.down)))
        case .constant(let text): found = text
        case .file(let part):
            let path = await sources.document().map { $0 as NSString }
            found = switch part {
            case .path: path.map(String.init)
            case .name: path?.lastPathComponent
            case .base: (path?.lastPathComponent as NSString?)?.deletingPathExtension
            case .directory: path?.deletingLastPathComponent
            }
        case .snippet(let name):
            guard let other = matches.first(where: { $0.label == name || $0.triggers.contains(name) }) else {
                throw ExpandError("there is no match with the label or the trigger '\(name)'")
            }
            let content = try await render(other, trigger: other.name, captures: [:], depth: filling.depth + 1)
            found = content?.template?.replacing("$|$", with: "")
        }
        return found?.isEmpty == true ? nil : found
    }

    /// Gets the value of `variable`, after the ones that it uses.
    private func resolve(_ variable: ExpandVar, of match: ExpandMatch, into values: inout [String: ExpandValue], waiting: [String], depth: Int) async throws {
        guard values[variable.name] == nil else { return }
        guard !waiting.contains(variable.name) else { throw ExpandError("the variables \(waiting.joined(separator: ", ")) use each other") }
        for name in variable.dependsOn + (variable.injects ? variable.kind.references : []) where values[name] == nil {
            guard let other = match.vars.first(where: { $0.name == name }) else { throw ExpandError("there is no variable '\(name)'") }
            try await resolve(other, of: match, into: &values, waiting: waiting + [variable.name], depth: depth)
        }
        values[variable.name] = try await value(variable.injects ? variable.kind.filled(values) : variable.kind, values, depth: depth)
    }

    private func value(_ kind: ExpandVar.Kind, _ values: [String: ExpandValue], depth: Int) async throws -> ExpandValue {
        switch kind {
        case .date(let format, let offset, let locale, let zone):
            return .text(try ExpandDate.text(format, date: sources.now().addingTimeInterval(offset), locale: locale, zone: zone))
        case .shell(let command, let shell, let trim):
            return .text(try await run(.shell(command: command, shell: shell), values, trim: trim))
        case .script(let arguments, let trim):
            return .text(try await run(.script(arguments), values, trim: trim))
        case .clipboard: return .text(await sources.clipboard())
        case .random(let choices): return .text(choices.randomElement() ?? "")
        case .echo(let text): return .text(text)
        case .choice(let choices):
            guard let id = await sources.choose(choices) else { throw ExpandCancelled() }
            return .text(id)
        case .form(let layout, let fields):
            guard let filled = await sources.form(layout, fields) else { throw ExpandCancelled() }
            return .fields(filled)
        case .match(let trigger):
            guard let other = matches.first(where: { $0.triggers.contains(trigger) }) else { throw ExpandError("there is no match with the trigger '\(trigger)'") }
            return .text(try await render(other, trigger: trigger, captures: [:], depth: depth + 1)?.template ?? "")
        }
    }

    private func run(_ program: ExpandProcess.Program, _ values: [String: ExpandValue], trim: Bool) async throws -> String {
        var environment: [String: String] = [:]
        // A script that was written for Espanso reads the second name.
        for (name, value) in values {
            for key in ["WM_VAR_", "ESPANSO_"].map({ $0 + name.uppercased() }) {
                switch value {
                case .text(let text): environment[key] = text
                case .fields(let fields): for (field, text) in fields { environment["\(key)_\(field.uppercased())"] = text }
                }
            }
        }
        // A program cannot get a text with a NUL in it.
        let output = try await sources.run(ExpandProcess(program: program, environment: environment.mapValues { $0.replacing("\0", with: "") }))
        return trim ? output.trimmingCharacters(in: .whitespacesAndNewlines) : output
    }
}

public extension ExpandMatch {
    /// Adds the variables of `shared` that the match uses, and the ones that those use, before its own.
    mutating func add(shared: [ExpandVar]) {
        var names = ExpandTemplate.references(in: content.template ?? "") + vars.flatMap { $0.dependsOn + $0.kind.references }
        var added: [ExpandVar] = []
        while let name = names.popLast() {
            guard !(vars + added).contains(where: { $0.name == name }), let variable = shared.first(where: { $0.name == name }) else { continue }
            added.append(variable)
            names += variable.dependsOn + variable.kind.references
        }
        vars = shared.filter(added.contains) + vars
    }
}

private extension ExpandVar.Kind {
    /// The names of the variables in the parameters.
    var references: [String] {
        var names: [String] = []
        // `mapped` visits every text.
        _ = mapped { text in
            names += ExpandTemplate.references(in: text)
            return text
        }
        return names
    }

    func filled(_ values: [String: ExpandValue]) throws -> Self { try mapped { try ExpandTemplate.fill($0, values) } }

    private func mapped(_ change: (String) throws -> String) rethrows -> Self {
        switch self {
        case .date(let format, let offset, let locale, let zone): .date(format: try change(format), offset: offset, locale: locale, zone: zone)
        case .shell(let command, let shell, let trim): .shell(command: try change(command), shell: shell, trim: trim)
        case .script(let arguments, let trim): .script(arguments: try arguments.map(change), trim: trim)
        case .clipboard: .clipboard
        case .random(let choices): .random(try choices.map(change))
        case .choice(let choices): .choice(try choices.map { ExpandChoice(id: try change($0.id), label: try change($0.label)) })
        case .echo(let text): .echo(try change(text))
        case .match(let trigger): .match(try change(trigger))
        case .form(let layout, let fields):
            .form(layout: try change(layout), fields: try fields.mapValues { field in
                var copy = field
                copy.initial = try change(field.initial)
                if case .choice(let options) = field.kind { copy.kind = .choice(try options.map(change)) }
                return copy
            })
        }
    }
}
