import Foundation
import Testing

@testable import Common

struct UpgradeTests {
    @Test func aCellarPathBecomesTheOptPath() {
        let path = "/opt/homebrew/Cellar/wm/0.4.2/wm.app"
        #expect(stableBundlePath(path, fileExists: { $0 == "/opt/homebrew/opt/wm/wm.app" }) == "/opt/homebrew/opt/wm/wm.app")
    }

    @Test func aCellarPathStaysWhenThereIsNoOptPath() {
        let path = "/opt/homebrew/Cellar/wm/0.4.2/wm.app"
        #expect(stableBundlePath(path, fileExists: { _ in false }) == path)
    }

    @Test func otherPathsStay() {
        #expect(stableBundlePath("/Applications/wm.app", fileExists: { _ in true }) == "/Applications/wm.app")
        #expect(stableBundlePath("/opt/homebrew/opt/wm/wm.app", fileExists: { _ in true }) == "/opt/homebrew/opt/wm/wm.app")
    }

    @Test func theSameBuildNeedsNoRestart() {
        #expect(!needsRestart(daemonVersion: "0.4.3", daemonBundle: "/Applications/wm.app", cliVersion: "0.4.3", cliBundle: "/Applications/wm.app", fileExists: { _ in true }))
    }

    @Test func anotherVersionNeedsARestart() {
        #expect(needsRestart(daemonVersion: "0.4.2", daemonBundle: nil, cliVersion: "0.4.3", cliBundle: nil, fileExists: { _ in true }))
    }

    @Test func aDaemonWithoutBundleIsJudgedByVersion() {
        #expect(!needsRestart(daemonVersion: "0.4.3", daemonBundle: nil, cliVersion: "0.4.3", cliBundle: "/x/wm.app", fileExists: { _ in true }))
    }

    @Test func aDaemonWhoseBundleIsGoneNeedsARestart() {
        #expect(needsRestart(daemonVersion: "0.4.3", daemonBundle: "/gone/wm.app", cliVersion: "0.4.3", cliBundle: "/x/wm.app", fileExists: { _ in false }))
    }

    @Test func aDaemonFromAnotherBundleNeedsARestart() {
        #expect(needsRestart(daemonVersion: "0.4.3", daemonBundle: "/a/wm.app", cliVersion: "0.4.3", cliBundle: "/b/wm.app", fileExists: { _ in true }))
    }
}

struct InstallChangeTests {
    private let first = FileIdentity(device: 1, inode: 100)

    @Test func theSameFileIsUnchanged() {
        #expect(InstallChange.between(launched: first, now: first) == .unchanged)
    }

    @Test func anotherFileAtTheSamePathIsReplaced() {
        #expect(InstallChange.between(launched: first, now: FileIdentity(device: 1, inode: 101)) == .replaced)
        #expect(InstallChange.between(launched: first, now: FileIdentity(device: 2, inode: 100)) == .replaced)
    }

    @Test func noFileAtThePathIsRemoved() {
        #expect(InstallChange.between(launched: first, now: nil) == .removed)
    }

    @Test func aDaemonThatKnewNoProgramHasNothingToCompare() {
        #expect(InstallChange.between(launched: nil, now: nil) == .unchanged)
        #expect(InstallChange.between(launched: nil, now: first) == .unchanged)
    }

    @Test func aMissingPathHasNoIdentityAndAFileHasOne() throws {
        #expect(FileIdentity.of(path: "/nonexistent/wm-\(UUID().uuidString)") == nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wm-identity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("wmd"), link = folder.appendingPathComponent("link")
        try Data("one".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let before = try #require(FileIdentity.of(path: link.path))
        #expect(before == FileIdentity.of(path: file.path))
        // What an upgrade does: a new file takes the place of the old one, under the same path.
        try FileManager.default.removeItem(at: file)
        try Data("two".utf8).write(to: file)
        #expect(InstallChange.between(launched: before, now: FileIdentity.of(path: link.path)) != .unchanged)
    }

    @Test func theSuccessorOfAnAppIsTheWmAtTheStablePath() {
        #expect(successorCLI(bundlePath: "/Applications/wm.app", isAppBundle: true, executableDirectory: nil) == "/Applications/wm.app/Contents/MacOS/wm")
        #expect(successorCLI(bundlePath: "/x/.build/debug", isAppBundle: false, executableDirectory: "/x/.build/debug") == "/x/.build/debug/wm")
        #expect(successorCLI(bundlePath: "/x", isAppBundle: false, executableDirectory: nil) == nil)
    }
}

struct VersionOrderTests {
    @Test(arguments: [("1.0.0", "1.1.0"), ("0.9.1", "0.10.0"), ("1.1", "1.1.1"), ("1.2.0-beta", "1.3.0"), ("0.5.1", "1.0.0")])
    func olderVersions(older: String, newer: String) {
        #expect(isOlderVersion(older, than: newer))
        #expect(!isOlderVersion(newer, than: older))
    }

    @Test func aVersionIsNotOlderThanItself() {
        #expect(!isOlderVersion("1.1.0", than: "1.1.0"))
        #expect(!isOlderVersion("1.1", than: "1.1.0"))
    }
}
