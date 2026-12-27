import Common
import Core
import Foundation
import Testing

/// The command table (`CommandSpec`), the places that run the commands and the shell completion each keep their own list of words.
/// These tests fail when the lists drift apart.
struct CommandConsistencyTests {
    private func repositoryFile(_ path: String) throws -> String {
        // Tests/ScriptingTests/CommandConsistencyTests.swift -> the repository root.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func completed(_ words: [String]) -> Set<String> {
        guard case let .candidates(list) = complete(words) else { return [] }
        return Set(list.map(\.word))
    }

    /// Textual on purpose: `App` has no test target. It catches a command in the table that nothing runs, not a wrong handler.
    @Test func everyCommandInTheTableHasAHandler() throws {
        let daemon = try repositoryFile("Sources/App/Controller.swift") + (try repositoryFile("Sources/App/Commands.swift"))
        let cli = try repositoryFile("Sources/Cli/main.swift")
        // A word is handled when a `case` line of the daemon names it (`case "hints", "scroll":`), or the CLI runs it itself.
        let caseLines = daemon.split(separator: "\n").filter { $0.contains("case \"") }
        let missing = commandNames.sorted().filter { word in
            !caseLines.contains { $0.contains("\"\(word)\"") } && !cli.contains("arguments.first == \"\(word)\"")
                && !cli.contains("[\"\(word)\"")
        }
        #expect(missing.isEmpty, "no handler found for: \(missing)")
    }

    @Test func layoutNamesAreCompletedFromTheLayoutKinds() {
        let layouts = Set(LayoutKind.allCases.map(\.rawValue))
        #expect(completed(["layout", "set", ""]) == layouts.union(["toggle"]))
        #expect(completed(["layout", "set", "toggle", ""]) == layouts)
        #expect(completed(["workspace", "all", ""]) == layouts)
    }

    /// Textual on purpose: `App` has no test target. The event taps are active and run on the main thread, so while quitting
    /// waits for other apps (restoring the windows) macOS holds every key and click of the Mac, unless the taps went first.
    @Test func quittingRemovesTheEventTapsBeforeAnythingThatWaits() throws {
        let main = try repositoryFile("Sources/App/main.swift")
        let body = try #require(main.components(separatedBy: "func applicationWillTerminate").dropFirst().first)
        let stop = try #require(body.range(of: "controller.stopListening()"))
        let server = try #require(body.range(of: "controller.stopServer()"))
        #expect(stop.lowerBound < server.lowerBound)
    }

    /// Textual on purpose: `App` has no test target. `brew upgrade` replaces the files of the running daemon while its event taps are
    /// on, so the taps must go before the new build is started, and nothing may install them again during the hand over.
    @Test func anUpgradeRemovesTheEventTapsBeforeTheNewBuildStarts() throws {
        let main = try repositoryFile("Sources/App/main.swift")
        let body = try #require(main.components(separatedBy: "private func installChanged").dropFirst().first)
        let stop = try #require(body.range(of: "controller.stopListening()"))
        let handOver = try #require(body.range(of: "handOver(before:"))
        #expect(stop.lowerBound < handOver.lowerBound)
        let checked = try #require(main.components(separatedBy: "private func accessibilityChecked").dropFirst().first)
        let guardRange = try #require(checked.range(of: "guard !handingOver"))
        let action = try #require(checked.range(of: "KeyTapAccess.action"))
        #expect(guardRange.lowerBound < action.lowerBound)
    }

    @Test func snapPlacesAreCompletedFromTheSnapPlaces() {
        #expect(completed(["window", "snap", ""]) == Set(SnapPlace.allCases.map(\.rawValue)))
    }

    @Test func directionsAreCompletedFromTheDirections() {
        let directions = Set(Direction.allCases.map(\.rawValue))
        #expect(directions.isSubset(of: completed(["focus", ""])))
        #expect(directions.isSubset(of: completed(["swap", ""])))
    }
}
