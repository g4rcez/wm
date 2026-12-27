import Core
import Foundation
import Testing
@testable import Platform

final class ThemeFilesTests {
    private final class Record: @unchecked Sendable {
        var commands: [String] = []
        var problems: [String] = []
    }

    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("wm-theme-\(ProcessInfo.processInfo.globallyUniqueString)")
    private let record = Record()
    private let nord = ColorTheme.named("nord")!
    private let dracula = ColorTheme.named("dracula")!
    private lazy var files = ThemeFiles(
        folder: root.appendingPathComponent("themes"), run: { [record] in record.commands.append($0) }, problem: { [record] in record.problems.append($0) })

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try write("accent {{accent}}", "in")
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func path(_ name: String) -> String { root.appendingPathComponent(name).path }
    private func write(_ text: String, _ name: String) throws { try text.write(toFile: path(name), atomically: true, encoding: .utf8) }
    private func read(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }

    private func update(_ theme: ColorTheme?, apps: [ThemeApp] = [], output: String? = nil) {
        var settings = ThemeFileSettings()
        settings.apps = apps
        if let output { settings.templates = [ThemeTemplate(input: path("in"), output: path(output), run: "reload")] }
        files.update(settings, theme: theme)
        files.finish()
    }

    @Test func aFileOfTheUserIsKeptOnce() throws {
        try write("mine", "out")
        update(nord, output: "out")
        update(dracula, output: "out")
        #expect(read("out") == "accent #bd93f9")
        #expect(read("out.before-wm") == "mine")
    }

    @Test func aFileThatWmMadeGetsNoCopy() {
        update(nord, output: "new/out")
        update(dracula, output: "new/out")
        #expect(read("new/out") == "accent #bd93f9")
        #expect(read("new/out.before-wm") == nil)
    }

    @Test func theCommandRunsOnlyWhenTheFileChanges() {
        update(nord, output: "out")
        update(nord, output: "out")
        #expect(record.commands == ["reload"])
    }

    @Test func aLinkStaysALink() throws {
        try write("mine", "real")
        try FileManager.default.createSymbolicLink(atPath: path("link"), withDestinationPath: path("real"))
        update(nord, output: "link")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: path("link")) == path("real"))
        #expect(read("real") == "accent #88c0d0")
    }

    @Test func aWrongTemplateWritesNothingAndSaysWhy() throws {
        try write("{{pink}}", "in")
        try write("mine", "out")
        update(nord, output: "out")
        #expect(read("out") == "mine")
        #expect(record.commands == [])
        #expect(record.problems == ["theme: \(path("in")): unknown color {{pink}}"])
    }

    @Test func withoutAThemeTheAppsGetAnEmptyFileAndTheOthersStay() {
        update(nord, apps: [.neovim], output: "out")
        #expect(read("themes/neovim.lua")?.contains("#88c0d0") == true)
        update(nil, apps: [.neovim], output: "out")
        #expect(read("themes/neovim.lua") == "")
        #expect(read("out") == "accent #88c0d0")
    }
}
