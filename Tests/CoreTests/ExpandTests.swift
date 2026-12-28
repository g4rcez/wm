import Foundation
import Testing
@testable import Core

@Suite("Text expansion: matching")
struct ExpandMatcherTests {
    /// Types `text` and gives the hits of its last character.
    private func hits(_ text: String, _ matches: [ExpandMatch], options: ExpandOptions = ExpandOptions()) -> [ExpandHit] {
        var matcher = ExpandMatcher(matches: matches, options: options)
        return text.map { matcher.type($0) }.last ?? []
    }

    private func match(_ trigger: String, _ change: (inout ExpandMatch) -> Void = { _ in }) -> ExpandMatch {
        var match = ExpandMatch(triggers: [trigger], content: .text("x"))
        change(&match)
        return match
    }

    @Test func aTriggerMatchesInTheMiddleOfAWord() {
        #expect(hits("abc;git", [match(";git")]) == [ExpandHit(match: 0, typed: ";git")])
        #expect(hits(";gi", [match(";git")]).isEmpty)
    }

    @Test func backspaceAndResetChangeWhatWasTyped() {
        var matcher = ExpandMatcher(matches: [match(";git")])
        _ = ";gix".map { matcher.type($0) }
        matcher.backspace()
        #expect(matcher.type("t").count == 1)
        _ = ";gi".map { matcher.type($0) }
        matcher.reset()
        #expect(matcher.type("t").isEmpty)
    }

    @Test func theLongestTriggerWins() {
        #expect(hits("a;cpf", [match("cpf"), match(";cpf")]).map(\.match) == [1])
    }

    @Test func twoMatchesWithOneTriggerAreBothFound() {
        #expect(hits(";a", [match(";a"), match(";a")]).map(\.match) == [0, 1])
    }

    @Test func aMatchThatIsOffInTheAppIsNotFound() {
        var matcher = ExpandMatcher(matches: [match(";a"), match(";a")])
        _ = matcher.type(";")
        #expect(matcher.type("a", isActive: { $0 == 1 }).map(\.match) == [1])
    }

    @Test func aWordNeedsBothEdges() {
        let word = match("ther") { $0.leftWord = true; $0.rightWord = true }
        #expect(hits("ther", [word]).isEmpty)
        #expect(hits("other ", [word]).isEmpty)
        #expect(hits("is ther.", [word]) == [ExpandHit(match: 0, typed: "ther.", separator: ".")])
    }

    @Test func aLeftWordNeedsNoSeparatorAfterIt() {
        let word = match("th") { $0.leftWord = true }
        #expect(hits("a th", [word]).count == 1)
        #expect(hits("ath", [word]).isEmpty)
    }

    @Test func theCaseOfTheTriggerIsFound() {
        let match = match(":hi") { $0.propagateCase = true }
        #expect(hits(":hi", [match]).map(\.letterCase) == [.asWritten])
        #expect(hits(":Hi", [match]).map(\.letterCase) == [.capitalized])
        #expect(hits(":HI", [match]).map(\.letterCase) == [.uppercase])
        #expect(hits(":hI", [match]).isEmpty)
    }

    @Test func aRegexGivesItsNamedGroups() {
        let regex = ExpandMatch(regex: #";d\[(?P<N>.*)\]"#, content: .text("x"))
        #expect(hits("on ;d[-15]", [regex]) == [ExpandHit(match: 0, typed: ";d[-15]", captures: ["N": "-15"])])
    }

    @Test func aGroupNameCanHaveAnUnderscoreAndAGroupCanBeMissing() {
        let regex = ExpandMatch(regex: #":(?P<first_name>\w+)(?P<x>!)?;"#, content: .text("x"))
        #expect(hits(":ann;", [regex]).first?.captures == ["first_name": "ann", "x": ""])
    }

    @Test func aRegexSeesOnlyTheLastCharacters() {
        var options = ExpandOptions()
        options.regexBuffer = 5
        let regex = ExpandMatch(regex: #"a.*z"#, content: .text("x"))
        #expect(hits("a123z", [regex], options: options).count == 1)
        #expect(hits("a1234z", [regex], options: options).isEmpty)
    }

    @Test func aSlowRegexDoesNotHoldTheKeyboard() {
        let regex = ExpandMatch(regex: #"(a+)+b"#, content: .text("x"))
        let start = Date()
        #expect(hits(String(repeating: "a", count: 40), [regex]).isEmpty)
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite("Text expansion: options")
struct ExpandSettingsTests {
    @Test func theFirstRuleThatFitsTheAppChangesTheOptions() {
        var settings = ExpandSettings()
        settings.options.clipboardThreshold = 20
        settings.apps = [ExpandAppRule(app: "Terminal", backend: .inject), ExpandAppRule(app: "Terminal", enabled: false), ExpandAppRule(title: "^Vault$", enabled: false)]
        let terminal = settings.options(for: ExpandApp(bundleID: "com.apple.Terminal", path: "", title: ""))
        #expect(terminal.enabled && terminal.backend == .inject && terminal.clipboardThreshold == 20)
        #expect(!settings.options(for: ExpandApp(bundleID: "x", path: "", title: "Vault")).enabled)
        #expect(settings.options(for: ExpandApp(bundleID: "x", path: "", title: "My Vault")) == settings.options)
    }

    @Test func offIsOffInEveryApp() {
        var settings = ExpandSettings()
        settings.options.enabled = false
        settings.apps = [ExpandAppRule(app: "x", enabled: true)]
        #expect(!settings.options(for: ExpandApp(bundleID: "x", path: "", title: "")).enabled)
    }
}

@Suite("Text expansion: text")
struct ExpandTemplateTests {
    @Test func variablesAndFieldsAreFilled() throws {
        let values: [String: ExpandValue] = ["link": .text("a.b"), "form": .fields(["input": "red"])]
        #expect(try ExpandTemplate.fill("[$|$]({{link}}) {{ form.input }}", values) == "[$|$](a.b) red")
        #expect(try ExpandTemplate.fill(#"\{\{link\}\} {{.Names}}"#, values) == "{{link}} {{.Names}}")
    }

    /// A value that looks like a variable stays as it is.
    @Test func aValueIsNotATemplate() throws {
        #expect(try ExpandTemplate.fill("{{a}}{{b}}", ["a": .text("{{b}}"), "b": .text("1")]) == "{{b}}1")
    }

    @Test(arguments: ["{{no}}", "{{form}}", "{{form.no}}", "{{link.x}}"])
    func aWrongVariableIsAnError(text: String) {
        #expect(throws: ExpandError.self) { try ExpandTemplate.fill(text, ["link": .text("a"), "form": .fields(["input": "red"])]) }
    }

    @Test func theCursorHintIsTakenOut() {
        #expect(ExpandTemplate.cursor(in: "```$|$```") == ("``````", 3))
        #expect(ExpandTemplate.cursor(in: "a👍🏾") == ("a👍🏾", 0))
        #expect(ExpandTemplate.cursor(in: "a$|$👍🏾b") == ("a👍🏾b", 2))
    }

    @Test func aFormHasTextAndFields() {
        #expect(ExpandTemplate.form("Hi [[name]]!\n[[body]]") == [[.text("Hi "), .field("name"), .text("!")], [.field("body")]])
        #expect(ExpandTemplate.replacement(ofForm: "Hi [[name]]", variable: "form") == "Hi {{form.name}}")
    }

    @Test(arguments: [
        ("a **b** _c_ `d<e` [f](https://g.h)", "a <strong>b</strong> <em>c</em> <code>d&lt;e</code> <a href=\"https://g.h\">f</a>"),
        ("# T\n\none\n\ntwo", "<h1>T</h1><p>one</p><p>two</p>"),
        ("- a\n- b", "<ul><li><p>a</p></li><li><p>b</p></li></ul>"),
    ])
    func markdownBecomesHTML(markdown: String, html: String) {
        #expect(ExpandMarkdown.html(markdown) == html)
    }

    @Test func datesFollowStrftime() throws {
        let date = Date(timeIntervalSince1970: 1_767_323_045) // 2026-01-02 03:04:05 UTC
        #expect(try ExpandDate.text("%d/%m/%Y %H:%M:%S", date: date, zone: "UTC") == "02/01/2026 03:04:05")
        #expect(try ExpandDate.text("%d/%m %H:%M %z %:z", date: date, zone: "America/Sao_Paulo") == "02/01 00:04 -0300 -03:00")
        #expect(try ExpandDate.text("%H:%M %z %:z", date: date, zone: "Asia/Kolkata") == "08:34 +0530 +05:30")
        #expect(try ExpandDate.text("%A %j %s %P 100%%", date: date, locale: "pt-BR", zone: "UTC").lowercased() == "sexta-feira 002 1767323045 am 100%")
        #expect(throws: ExpandError.self) { try ExpandDate.text("%d", date: date, zone: "Mars/Base") }
    }
}

@MainActor
@Suite("Text expansion: rendering")
struct ExpandRendererTests {
    private func render(_ match: ExpandMatch, captures: [String: String] = [:], letterCase: ExpandHit.Case = .asWritten, matches: [ExpandMatch] = [],
                        _ setUp: (inout ExpandSources) -> Void = { _ in }) async throws -> ExpandContent? {
        var sources = ExpandSources()
        setUp(&sources)
        return try await ExpandRenderer(matches: matches, sources: sources).render(match, trigger: ";t", captures: captures, letterCase: letterCase)
    }

    private func shell(_ name: String, _ command: String, trim: Bool = true) -> ExpandVar {
        ExpandVar(name: name, kind: .shell(command: command, shell: nil, trim: trim))
    }

    @Test func aCommandGetsTheVariablesBeforeIt() async throws {
        let match = ExpandMatch(content: .text("{{url}}"), vars: [ExpandVar(name: "clipboard", kind: .clipboard), shell("url", "clean {{N}}")])
        var asked: ExpandProcess?
        let content = try await render(match, captures: ["N": "5"]) {
            $0.clipboard = { "http://a" }
            $0.run = { asked = $0; return "done\n" }
        }
        #expect(content == .text("done"))
        #expect(asked == ExpandProcess(program: .shell(command: "clean 5", shell: nil), environment: [
            "WM_VAR_CLIPBOARD": "http://a", "WM_VAR_N": "5", "ESPANSO_CLIPBOARD": "http://a", "ESPANSO_N": "5",
        ]))
    }

    @Test func aFormGivesItsFieldsToACommand() async throws {
        let form = ExpandVar(name: "form", kind: .form(layout: "[[input]]", fields: [:]))
        let match = ExpandMatch(content: .text("{{hex}}"), vars: [form, shell("hex", "hex '{{form.input}}'")])
        let content = try await render(match) {
            $0.form = { layout, _ in layout == "[[input]]" ? ["input": "red"] : nil }
            $0.run = { "\($0.program) \($0.environment["WM_VAR_FORM_INPUT"] ?? "")" }
        }
        #expect(content == .text(#"shell(command: "hex \'red\'", shell: nil) red"#))
    }

    @Test func aCancelledFormGivesNothingAndRunsNothing() async throws {
        let match = ExpandMatch(content: .text("{{a}}"), vars: [ExpandVar(name: "form", kind: .form(layout: "[[x]]", fields: [:])), shell("a", "a")])
        await #expect(throws: ExpandCancelled.self) {
            try await render(match) { $0.run = { _ in Issue.record("it ran a command"); return "" } }
        }
    }

    /// Only the shared variables that the match uses are added, with the ones that those use.
    @Test func sharedVariablesAreAddedWhenNeeded() async throws {
        let shared = [shell("unused", "no"), ExpandVar(name: "greet", kind: .echo("Hi {{name}}")), ExpandVar(name: "name", kind: .echo("Ann"))]
        var match = ExpandMatch(content: .text("{{greet}}!"))
        match.add(shared: shared)
        #expect(match.vars.map(\.name) == ["greet", "name"])
        #expect(try await render(match) == .text("Hi Ann!"))
    }

    @Test func variablesThatUseEachOtherAreAnError() async {
        let loop = [ExpandVar(name: "a", kind: .echo("{{b}}")), ExpandVar(name: "b", kind: .echo("{{a}}"))]
        await #expect(throws: ExpandError.self) { try await render(ExpandMatch(content: .text("{{a}}"), vars: loop)) }
    }

    @Test func aMatchCanUseAnotherMatchButNotItself() async throws {
        let one = ExpandMatch(triggers: [";one"], content: .text("1"))
        let two = ExpandMatch(content: .text("{{o}}2"), vars: [ExpandVar(name: "o", kind: .match(";one"))])
        #expect(try await render(two, matches: [one]) == .text("12"))
        let loop = ExpandMatch(triggers: [";loop"], content: .text("{{o}}"), vars: [ExpandVar(name: "o", kind: .match(";loop"))])
        await #expect(throws: ExpandError.self) { try await render(loop, matches: [loop]) }
    }

    @Test func aFunctionGetsTheTriggerAndTheVariables() async throws {
        let match = ExpandMatch(content: .function(7), vars: [ExpandVar(name: "a", kind: .echo("1"))])
        let content = try await render(match, captures: ["N": "5"]) { $0.call = { .text("\($0) \($1.trigger) \($1.values.count)") } }
        #expect(content == .text("7 ;t 2"))
    }

    @Test func theTextTakesTheCaseOfTheTrigger() async throws {
        var match = ExpandMatch(content: .text("although it"))
        #expect(try await render(match, letterCase: .capitalized) == .text("Although it"))
        #expect(try await render(match, letterCase: .uppercase) == .text("ALTHOUGH IT"))
        match.uppercaseStyle = .capitalizeWords
        #expect(try await render(match, letterCase: .uppercase) == .text("Although It"))
    }
}
