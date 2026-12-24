@testable import Core
import Foundation
import Testing
@testable import Platform

/// These run real shells: that is what the code is for.
struct ExpandCommandTests {
    private let commands = ExpandCommand(loginShell: "/bin/zsh")

    private func shell(_ command: String, _ shell: String? = nil, _ environment: [String: String] = [:]) -> ExpandProcess {
        ExpandProcess(program: .shell(command: command, shell: shell), environment: environment)
    }

    @Test func aCommandSeesTheVariablesAndTheHomeFolder() async throws {
        #expect(try await commands.run(shell("printf %s \"$WM_VAR_N\"", nil, ["WM_VAR_N": "a b $(id)"])) == "a b $(id)")
        #expect(try await commands.run(shell("pwd")) == NSHomeDirectory() + "\n")
    }

    @Test func aScriptGetsItsArgumentsAsTheyAre() async throws {
        #expect(try await commands.run(ExpandProcess(program: .script(["printf", "%s|", "a b", "$HOME", "~/x"]), environment: [:])) == "a b|$HOME|\(NSHomeDirectory())/x|")
    }

    @Test func anErrorWithoutOutputIsAnErrorAndWithOutputIsNot() async throws {
        await #expect(throws: ExpandError("the command ended with status 3")) { try await commands.run(shell("exit 3")) }
        #expect(try await commands.run(shell("echo found; exit 1")) == "found\n")
    }

    @Test(arguments: [("/bin/zsh", "zsh"), ("/opt/homebrew/bin/bash", "bash"), ("/opt/homebrew/bin/fish", "sh"), ("", "sh")])
    func theLoginShellRunsACommandWhenItsSyntaxFits(login: String, expected: String) {
        #expect(ExpandCommand.arguments(of: .shell(command: "x", shell: nil), loginShell: login) == [expected, "-c", "x"])
        #expect(ExpandCommand.arguments(of: .shell(command: "x", shell: "fish"), loginShell: login) == ["fish", "-c", "x"])
    }

    /// A login shell that does not work must not stop the commands.
    @Test func withoutALoginShellTheCommandsStillRun() async throws {
        let commands = ExpandCommand(loginShell: "/nowhere/zsh")
        #expect(try await commands.run(shell("echo ok", "sh")) == "ok\n")
    }

    @Test func manyCommandsAtOnceDoNotMixTheirOutput() async throws {
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for index in 0..<20 { group.addTask { (index, try await commands.run(shell("printf \(index)", "sh"))) } }
            for try await (index, output) in group { #expect(output == String(index)) }
        }
    }
}
