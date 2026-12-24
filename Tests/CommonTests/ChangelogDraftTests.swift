import Foundation
import Testing

/// `scripts/changelog.sh draft`, which `make publish` runs when `## Unreleased` has no entry: the real script, in a git repository
/// of its own.
@Suite(.serialized)
struct ChangelogDraftTests {
    private struct Run {
        var status: Int32
        var output: String
    }

    private static let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("scripts/changelog.sh").path

    private static let changelog = """
        # Changelog

        ## Unreleased

        ## 1.0.0 - 2026-01-01

        ### Added

        - **Older entry.** Stays where it is.

        """

    /// A repository with the changelog and the tag `v1.0.0`, then a commit for each subject.
    private func repository(subjects: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wm-changelog-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.changelog.write(to: folder.appendingPathComponent("CHANGELOG.md"), atomically: true, encoding: .utf8)
        try git(folder, "init", "-q", "-b", "main")
        try git(folder, "add", "CHANGELOG.md")
        try git(folder, "commit", "-q", "-m", "chore: start")
        try git(folder, "tag", "v1.0.0")
        for (index, subject) in subjects.enumerated() {
            try "\(index)".write(to: folder.appendingPathComponent("file-\(index).txt"), atomically: true, encoding: .utf8)
            try git(folder, "add", "-A")
            try git(folder, "commit", "-q", "-m", subject)
        }
        return folder
    }

    @discardableResult
    private func git(_ folder: URL, _ arguments: String...) throws -> Run {
        // The identity is for this repository only; it never touches the one of the user.
        try run("/usr/bin/git", ["-c", "user.name=test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"] + arguments, in: folder)
    }

    private func draft(in folder: URL, _ arguments: String...) throws -> Run {
        try run("/bin/bash", [Self.script, "draft", "CHANGELOG.md"] + arguments, in: folder)
    }

    private func run(_ executable: String, _ arguments: [String], in folder: URL) throws -> Run {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Run(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    private func text(of folder: URL) throws -> String {
        try String(contentsOf: folder.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
    }

    @Test func commitsThatChangeWhatUsersSeeBecomeEntriesInTheirSections() throws {
        let folder = try repository(subjects: [
            "feat(select): paste the clipboard into the search", "fix(layout): keep every window on screen",
            "refactor(core): split the engine", "fix: stop a crash on wake",
        ])
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(try draft(in: folder).status == 0)
        let changelog = try text(of: folder)
        #expect(changelog.contains("""
            ## Unreleased

            ### Added

            - **select:** paste the clipboard into the search.

            ### Changed

            - **core:** split the engine.

            ### Fixed

            - **layout:** keep every window on screen.
            - Stop a crash on wake.

            ## 1.0.0 - 2026-01-01
            """))
        #expect(changelog.contains("- **Older entry.** Stays where it is."))
    }

    @Test func docsTestsChoresAndReleaseCommitsAreLeftOut() throws {
        let folder = try repository(subjects: [
            "docs(readme): say more", "test(core): cover it", "chore(release): v1.0.1", "ci: cache the build", "not a conventional subject",
        ])
        defer { try? FileManager.default.removeItem(at: folder) }

        let result = try draft(in: folder)
        #expect(result.status == 1)
        #expect(result.output.contains("says what changed for users"))
        // Nothing was written: the changelog is as it was.
        #expect(try text(of: folder) == Self.changelog)
    }

    @Test func aBreakingChangeIsListedAsChanged() throws {
        let folder = try repository(subjects: ["feat(config)!: rename the bar keys"])
        defer { try? FileManager.default.removeItem(at: folder) }

        let printed = try draft(in: folder, "--print").output
        #expect(printed.contains("### Changed"))
        #expect(!printed.contains("### Added"))
    }

    @Test func printShowsTheEntriesAndWritesNothing() throws {
        let folder = try repository(subjects: ["fix(layout): keep every window on screen"])
        defer { try? FileManager.default.removeItem(at: folder) }

        let result = try draft(in: folder, "--print")
        #expect(result.status == 0)
        #expect(result.output.contains("- **layout:** keep every window on screen."))
        #expect(try text(of: folder) == Self.changelog)
    }

    @Test func onlyTheCommitsAfterTheLatestTagCount() throws {
        let folder = try repository(subjects: ["fix(layout): the fix of the next release"])
        defer { try? FileManager.default.removeItem(at: folder) }
        try "x".write(to: folder.appendingPathComponent("early.txt"), atomically: true, encoding: .utf8)

        // A commit that came before the tag is not drafted again.
        try git(folder, "add", "-A")
        try git(folder, "commit", "-q", "-m", "fix(layout): shipped already")
        try git(folder, "tag", "v1.0.1")
        try "y".write(to: folder.appendingPathComponent("late.txt"), atomically: true, encoding: .utf8)
        try git(folder, "add", "-A")
        try git(folder, "commit", "-q", "-m", "feat(bar): a new widget")

        let printed = try draft(in: folder, "--print").output
        #expect(printed.contains("- **bar:** a new widget."))
        #expect(!printed.contains("shipped already"))
        #expect(!printed.contains("the fix of the next release"))
    }

    @Test func aDraftedChangelogPassesTheCheckAndKeepsItsReleaseNotes() throws {
        let folder = try repository(subjects: ["fix(layout): keep every window on screen"])
        defer { try? FileManager.default.removeItem(at: folder) }

        let before = try run("/bin/bash", [Self.script, "check", "CHANGELOG.md"], in: folder)
        #expect(before.status == 1)
        #expect(try draft(in: folder).status == 0)
        let after = try run("/bin/bash", [Self.script, "check", "CHANGELOG.md"], in: folder)
        #expect(after.status == 0)
        let notes = try run("/bin/bash", [Self.script, "notes", "CHANGELOG.md"], in: folder).output
        #expect(notes.hasPrefix("### Fixed"))
        #expect(!notes.contains("Older entry"))
    }

    @Test func theCheckWarnsAboutANewFeatureWithoutALinkToItsDocs() throws {
        let folder = try repository(subjects: [])
        defer { try? FileManager.default.removeItem(at: folder) }
        try """
            ## Unreleased

            ### Added

            - **With docs.** It is new.
              See [Grid](https://wm.garcez.dev/docs/layouts#grid).
            - **Without docs.** It is new too.

            ### Fixed

            - **A fix.** It needs no link.

            """.write(to: folder.appendingPathComponent("CHANGELOG.md"), atomically: true, encoding: .utf8)

        let check = try run("/bin/bash", [Self.script, "check", "CHANGELOG.md"], in: folder)
        #expect(check.status == 0)
        #expect(check.output == "warning: no link to the docs: - **Without docs.** It is new too.\n")
    }
}
