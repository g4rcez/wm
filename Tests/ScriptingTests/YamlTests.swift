import Foundation
import Testing
@testable import Scripting

@Suite("YAML")
struct YamlTests {
    @Test func aMatchFileOfEspanso() throws {
        let text = #"""
        # comment
        matches:
            - trigger: ;now   # after a value
              replace: "{{now}}"
              vars:
                  - name: now
                    type: date
                    params: {format: "%d/%m/%Y %H:%M"}
            - replace: 'it''s #1'
              triggers: [";a", ;b]
              word: true
        imports:
        - ~/.shortcuts.yml
        """#
        #expect(try parseYaml(text) == .table([
            "matches": .array([
                .table([
                    "trigger": .string(";now"), "replace": .string("{{now}}"),
                    "vars": .array([.table(["name": .string("now"), "type": .string("date"), "params": .table(["format": .string("%d/%m/%Y %H:%M")])])]),
                ]),
                .table(["replace": .string("it's #1"), "triggers": .array([.string(";a"), .string(";b")]), "word": .bool(true)]),
            ]),
            "imports": .array([.string("~/.shortcuts.yml")]),
        ]))
    }

    @Test func aScalarGoesOnInTheNextLines() throws {
        let text = #"""
        plain: one two
          three

          four
        single: 'one
          two'
        double: "one \
          two\n\
          \  three\r

          four"
        """#
        #expect(try parseYaml(text) == .table([
            "plain": .string("one two three\nfour"), "single": .string("one two"), "double": .string("one two\n  three\r\nfour"),
        ]))
    }

    @Test func blockScalars() throws {
        let text = """
        keep: |
          a
            b

          c
        strip: |-
          a
        plus: |+
          a

        fold: >-
          a
          b

          c
            d
        """
        #expect(try parseYaml(text) == .table([
            "keep": .string("a\n  b\n\nc\n"), "strip": .string("a"), "plus": .string("a\n\n"), "fold": .string("a b\nc\n  d"),
        ]))
    }

    /// A number that would not look the same as text stays text, and the words of YAML 1.1 are not booleans.
    @Test(arguments: [
        ("12", LuaValue.number(12)), ("-1.5", .number(-1.5)), ("1.0", .string("1.0")), ("007", .string("007")), ("04538-133", .string("04538-133")),
        ("off", .string("off")), ("yes", .string("yes")), ("true", .bool(true)), ("~", .nil), ("!!str 12", .string("12")), ("https://a.b/#c", .string("https://a.b/#c")),
        ("\"\\u00e9\\ud83d\\ude00\"", .string("é😀")),
    ])
    func scalars(text: String, expected: LuaValue) throws {
        #expect(try parseYaml("- " + text) == .array([expected]))
    }

    @Test func anchorsAndMerges() throws {
        let text = """
        base: &base {type: shell, trim: true}
        own:
          <<: *base
          type: date
        same: *base
        """
        #expect(try parseYaml(text) == .table([
            "base": .table(["type": .string("shell"), "trim": .bool(true)]),
            "own": .table(["type": .string("date"), "trim": .bool(true)]),
            "same": .table(["type": .string("shell"), "trim": .bool(true)]),
        ]))
    }

    @Test(arguments: [
        ("a: 1\na: 2", "line 2"), ("a: b: c", "line 1"), ("a: 'x", "not closed"), ("a:\n\t- b", "tab"), ("a: [1, 2", "expected ','"), ("a: *no", "anchor"),
        ("- a\n b: c", "line 2"), ("a:\n    b: 1\n  c: 2", "line 3"), ("? a", "complex"), ("a: \"\\q\"", "escape"), ("a: 1\nb", "key: value"),
    ])
    func mistakesSayWhere(text: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try parseYaml(text) }
        #expect(error?.message.contains(expected) == true, "\(error?.message ?? "")")
    }

    @Test func aVeryDeepFileIsAnErrorAndNotACrash() {
        #expect(throws: ConfigError.self) { try parseYaml(String(repeating: "[", count: 100_000)) }
        #expect(throws: ConfigError.self) { try parseYaml(String(repeating: "- ", count: 100_000)) }
    }

    @Test func anEmptyFileIsNothing() throws {
        #expect(try parseYaml("") == .nil)
        #expect(try parseYaml("# only\n---\n") == .nil)
    }
}
