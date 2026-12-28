import Testing
@testable import Common

struct NotifyRequestTests {
    @Test func aTextAloneIsAMessageOfWm() throws {
        #expect(try parseNotify(["build", "done"]) == NotifyRequest(type: .wm, text: "build done", seconds: 2))
    }

    @Test(arguments: [["-t", "native", "done"], ["--type", "native", "done"], ["--type=native", "done"], ["done", "-t", "native"]])
    func theTypeChoosesTheNotificationOfMacOS(words: [String]) throws {
        #expect(try parseNotify(words) == NotifyRequest(type: .native, text: "done", seconds: 2))
    }

    @Test func theSecondsAreForTheMessageOfWm() throws {
        #expect(try parseNotify(["--type=wm", "--seconds=5", "done"]) == NotifyRequest(type: .wm, text: "done", seconds: 5))
    }

    @Test(arguments: [
        (["-t", "email", "done"], "-t needs wm or native"),
        (["done", "--type"], "--type needs wm or native"),
        (["--type=", "done"], "--type needs wm or native"),
        (["--type=native"], "notify needs a text"),
        (["--seconds=0", "done"], "--seconds needs a positive number"),
        (["--seconds=3", "-t", "native", "done"], "--seconds is only for --type=wm: macOS decides how long its notification stays"),
        (["--sound", "done"], "unknown option --sound"),
    ])
    func aWrongOptionIsExplained(words: [String], message: String) {
        #expect(throws: NotifyError(description: message)) { try parseNotify(words) }
    }
}
