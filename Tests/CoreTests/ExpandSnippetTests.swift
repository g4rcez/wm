import Foundation
import Testing
@testable import Core

@MainActor
@Suite("Text expansion: placeholders")
struct ExpandSnippetTests {
    /// Noon in the time zone of the Mac, on Wednesday 15 June 2022.
    private static let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2022, month: 6, day: 15, hour: 12, minute: 4, second: 5))!

    private func render(_ text: String, _ syntax: ExpandSyntax, vars: [ExpandVar] = [], matches: [ExpandMatch] = [],
                        _ setUp: (inout ExpandSources) -> Void = { _ in }) async throws -> String? {
        var sources = ExpandSources()
        sources.now = { Self.now }
        sources.clipboard = { " Foo \"$1 {date}\" " }
        sources.copied = { $0 == 1 ? "older" : nil }
        sources.document = { "/tmp/a dir/example-123.456-TEST.js" }
        setUp(&sources)
        var match = ExpandMatch(triggers: [";t"], content: .text(text), vars: vars)
        match.syntax = syntax
        return try await ExpandRenderer(matches: matches, sources: sources).render(match, trigger: ";t")?.template
    }

    @Test(arguments: [
        ("{clipboard}", " Foo \"$1 {date}\" "),
        ("{clipboard | trim | uppercase}", "FOO \"$1 {DATE}\""),
        ("{clipboard|trim|percent-encode}", "Foo%20%22%241%20%7Bdate%7D%22"),
        ("{clipboard | trim | json-stringify}", #""Foo \"$1 {date}\"""#),
        ("{clipboard offset=1}/{clipboard offset=2}/{clipboard offset=1 | raw}", "older//older"),
        ("a{cursor}b{cursor}", "a$|$b"),
        (#"{date format="yyyy-MM-dd'T'HH:mm"}"#, "2022-06-15T12:04"),
        (#"{date format="yyyy-MM-dd" offset="+3M -5d"}"#, "2022-09-10"),
        (#"{time format="HH:mm" offset=-90m}"#, "10:34"),
        (#"{day locale="fr-FR" offset=+1d}"#, "jeudi"),
        (#"{date locale="fr-FR"}"#, "15 juin 2022"),
        (#"{time locale="en-US-u-hc-h23"}"#, "12:04"),
        ("$CURRENT_YEAR-${CURRENT_MONTH}-$CURRENT_DATE $CURRENT_HOUR:$CURRENT_MINUTE:$CURRENT_SECOND.$CURRENT_MILLISECOND", "2022-06-15 12:04:05.000"),
        ("${TM_SELECTED_TEXT:nothing}", "nothing"),
        ("$TM_FILENAME_BASE in $TM_DIRECTORY", "example-123.456-TEST in /tmp/a dir"),
    ])
    func namedPlaceholders(text: String, expected: String) async throws {
        #expect(try await render(text, .named) == expected)
    }

    /// What was text before the placeholders came is text still.
    @Test(arguments: [
        "costs $10", "awk '{print $1}' $0", "${1}", "${1:-x}", "$HOME/${PATH}", "{name} {dat} { date }", #"{date offset="+ 2d"}"#,
        #"{date format="yyyy" locale="fr-FR"}"#, "{date locale=en_US}", "{date locale=xx-YY}", "{clipboard | shout}", "{browser-tab}", "${CLIPBOARD:a", "$TM_LINE_NUMBER",
        "$|$ {", "a\\b \\$x",
    ])
    func otherTextStays(text: String) async throws {
        #expect(try await render(text, .named) == text)
    }

    @Test func aBackslashKeepsAPlaceholderAsText() async throws {
        #expect(try await render(#"\{clipboard} \$CLIPBOARD \{\{date\}\}"#, .named) == "{clipboard} $CLIPBOARD {{date}}")
    }

    @Test func variablesOfTheMatchStillWork() async throws {
        let vars = [ExpandVar(name: "date", kind: .echo("$UUID"))]
        #expect(try await render("{{date}} {date format=yyyy}", .named, vars: vars) == "$UUID 2022")
        #expect(try await render("{{date}} {{other}}", .vscode, vars: vars) == "$UUID {{other}}")
        await #expect(throws: ExpandError.self) { try await render("{{other}}", .named) }
    }

    /// The examples of the documentation of VS Code.
    @Test(arguments: [
        (#"${TM_FILENAME/(.*)\..+$/$1/}"#, "example-123.456-TEST"),
        (#"${TM_FILENAME/[\.]/_/}"#, "example-123_456-TEST.js"),
        (#"${TM_FILENAME/[\.-]/_/g}"#, "example_123_456_TEST_js"),
        (#"${TM_FILENAME/(.*)/${1:/upcase}/}"#, "EXAMPLE-123.456-TEST.JS"),
        (#"${TM_FILENAME/[^0-9a-z]//gi}"#, "example123456TESTjs"),
        (#"${TM_FILENAME/.*(TEST)?(nope)?.*/${2:?yes:no}/}"#, "no"),
        (#"${TM_FILENAME/^nope/${1:-other}/}"#, "other"),
        (#"${TM_DIRECTORY/.*\/(a) (dir)/${2:/capitalize}${1:+!}/}"#, "Dir!"),
        (#"\$MyVar = 2 \} \\ $unknown ${unknown:x}$TM_LINE_NUMBER"#, #"$MyVar = 2 } \ unknown x"#),
        ("<p>{date}</p>$0;", "<p>{date}</p>$|$;"),
        ("${0:end}.", "end$|$."),
    ])
    func theSyntaxOfVSCode(text: String, expected: String) async throws {
        #expect(try await render(text, .vscode) == expected)
    }

    @Test(arguments: [
        ("fooBarBaz", "pascalcase", "FooBarBaz"), ("foo-bar baz", "camelcase", "fooBarBaz"), ("fooBarBaz", "snakecase", "foo_bar_baz"), ("fooBar baz", "kebabcase", "foo-bar-baz"),
    ])
    func theCaseChanges(text: String, name: String, expected: String) async throws {
        #expect(try await render("${CLIPBOARD/(.*)/${1:/\(name)}/}", .vscode) { $0.clipboard = { text } } == expected)
    }

    @Test func tabstopsAreAskedOnceInTheirOrder() async throws {
        var layout = "", fields: [String: ExpandField] = [:]
        let text = try await render("for (const ${2:element} of ${1:array}) { $2; ${3|a,b\\,c|} ${1/a/A/} $0}", .vscode) {
            $0.form = { layout = $0; fields = $1; return ["value1": "all", "value2": "$0 {{x}}", "value3": "a"] }
        }
        #expect(layout == "array: [[value1]]\nelement: [[value2]]\n3: [[value3]]")
        #expect(fields == [
            "value1": ExpandField(initial: "array", label: "array"), "value2": ExpandField(initial: "element", label: "element"),
            "value3": ExpandField(kind: .choice(["a", "b,c"]), label: "3"),
        ])
        #expect(text == "for (const $0 {{x}} of all) { $0 {{x}}; a All $|$}")
    }

    @Test func aPlaceholderInsideAnotherIsPartOfItsText() async throws {
        var fields: [String: ExpandField] = [:]
        _ = try await render("${1:another ${2:$CURRENT_YEAR}}", .vscode) { $0.form = { fields = $1; return [:] } }
        #expect(fields == ["value1": ExpandField(initial: "another 2022", label: "another 2022")])
    }

    @Test func argumentsWithOneNameAreOneField() async throws {
        var layout = "", fields: [ExpandField] = []
        let text = try await render(#"{argument name="to ne" options="happy, sad"} {argument name="to ne" default="sad" | uppercase} {argument} {argument} ${1:n}"#, .named) {
            $0.form = { form, all in
                layout = form
                fields = all.sorted { $0.key < $1.key }.map(\.value)
                return ["argument1": "x", "argument2": "", "argument_74_6f_20_6e_65": "happy", "value1": "z"]
            }
        }
        #expect(layout == "n: [[value1]]\nto ne: [[argument_74_6f_20_6e_65]]\n3: [[argument1]]\n4: [[argument2]]")
        #expect(fields.contains(ExpandField(kind: .choice(["happy", "sad"]), initial: "sad", label: "to ne")))
        #expect(text == "happy HAPPY x  z")
    }

    @Test func theOtherKindsOfTextHavePlaceholdersAndNoCursor() async throws {
        let sources = { () -> ExpandSources in
            var sources = ExpandSources()
            sources.clipboard = { "x" }
            sources.selection = { "chosen" }
            return sources
        }()
        let renderer = ExpandRenderer(matches: [], sources: sources)
        #expect(try await renderer.render(ExpandMatch(content: .html("<b>{clipboard}</b>{cursor}")), trigger: "") == .html("<b>x</b>"))
        #expect(try await renderer.render(ExpandMatch(content: .markdown("**$CLIPBOARD** {selection}")), trigger: "") == .markdown("**x** chosen"))
    }

    /// The text of a function can hold what the user copied, so it goes in as it is.
    @Test func theResultOfAFunctionIsNotRead() async throws {
        var sources = ExpandSources()
        sources.call = { _, _ in .text("{date} $1") }
        #expect(try await ExpandRenderer(matches: [], sources: sources).render(ExpandMatch(content: .function(1)), trigger: "") == .text("{date} $1"))
    }

    /// The keys that wait are let go before a window opens.
    @Test(arguments: [("{argument}", true), ("${1:a}", true), ("{snippet name=a}", true), ("$1 {date}", false), ("plain", false)])
    func aTextThatOpensAFormSaysSo(text: String, expected: Bool) {
        #expect(ExpandMatch(content: .text(text)).asks == expected)
    }

    @Test func aCancelledFormGivesNothing() async {
        await #expect(throws: ExpandCancelled.self) { try await render("{argument}", .named) }
    }

    @Test func aSnippetGivesItsText() async throws {
        var other = ExpandMatch(triggers: [";o"], content: .text("o{cursor}"))
        other.label = "Other one"
        #expect(try await render(#"{snippet name="Other one"}{snippet name=";o"}{cursor}!"#, .named, matches: [other]) == "oo$|$!")
        await #expect(throws: ExpandError.self) { try await render("{snippet name=no}", .named) }
        let loop = ExpandMatch(triggers: [";t"], content: .text("{snippet name=\";t\"}"))
        await #expect(throws: ExpandError.self) { try await render("{snippet name=\";t\"}", .named, matches: [loop]) }
    }

    @Test func randomValuesHaveTheirForm() async throws {
        let text = try #require(try await render("$RANDOM $RANDOM_HEX $UUID {uuid} $CURRENT_TIMEZONE_OFFSET $CURRENT_SECONDS_UNIX", .named))
        #expect(text.wholeMatch(of: /\d{6} [0-9a-f]{6} [0-9a-f-]{36} [0-9a-f-]{36} [+-]\d\d:\d\d \d{10}/) != nil, "\(text)")
    }

    @Test func aTextThatNeverEndsIsReadInTime() async throws {
        let text = String(repeating: "${1:", count: 200)
        #expect(try await render(text, .vscode) == text)
    }
}
