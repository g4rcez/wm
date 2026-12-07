import Foundation
import Testing

@testable import Common

struct VersionTests {
    @Test func theVersionIsThreeNumbers() {
        #expect(wmVersion.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil, "\(wmVersion)")
    }

    private func plist(commit: String?) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wm-version-\(UUID().uuidString).plist")
        var dictionary: [String: Any] = ["CFBundleName": "wm"]
        if let commit { dictionary["WMCommit"] = commit }
        try (dictionary as NSDictionary).write(to: url)
        return url
    }

    @Test func theLineHasTheVersionAndTheCommit() {
        #expect(versionLine(commit: "3b1c9ad04f2e") == "wm \(wmVersion) (commit 3b1c9ad04f2e)")
    }

    @Test func aBuildWithoutACommitPrintsOnlyTheVersion() {
        #expect(versionLine(commit: nil) == "wm \(wmVersion)")
    }

    @Test func theCommitIsReadFromTheInfoPlist() throws {
        let url = try plist(commit: "3b1c9ad04f2e")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(buildCommit(infoPlist: url) == "3b1c9ad04f2e")
    }

    @Test func aBuildWithUncommittedChangesSaysSo() throws {
        let url = try plist(commit: "3b1c9ad04f2e-dirty")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(buildCommit(infoPlist: url) == "3b1c9ad04f2e-dirty")
    }

    @Test func aPlistWithoutTheKeyHasNoCommit() throws {
        let url = try plist(commit: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(buildCommit(infoPlist: url) == nil)
    }

    @Test func aMissingPlistHasNoCommit() {
        #expect(buildCommit(infoPlist: URL(fileURLWithPath: "/nonexistent/Info.plist")) == nil)
    }

    @Test(arguments: ["", "main", "3b1c9ad; rm -rf", "XYZ1234", "abc"])
    func onlyAHashIsPrinted(value: String) throws {
        let url = try plist(commit: value)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(buildCommit(infoPlist: url) == nil)
    }
}
