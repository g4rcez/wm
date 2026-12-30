import Testing
@testable import Core

struct WorkspacePillTests {
    private let workspaces = [
        WorkspaceStatus(name: "10", layout: .tiling, count: 1), WorkspaceStatus(name: "2", layout: .tiling, count: 0),
        WorkspaceStatus(name: "1", layout: .tiling, count: 3), WorkspaceStatus(name: "mail", layout: .tiling, count: 0, persistent: true),
        WorkspaceStatus(name: "3", layout: .tiling, count: 0),
    ]

    private func pills(_ windows: [(String, Int32, Bool)] = [], _ change: (inout MenuBarSettings) -> Void = { _ in }) -> [WorkspacePill] {
        var settings = MenuBarSettings()
        change(&settings)
        return WorkspacePill.list(workspaces, current: "3", windows: windows, settings: settings)
    }

    @Test func theWorkspacesWithWindowsTheKeptOnesAndTheCurrentOneShowInOrder() {
        #expect(pills().map(\.name) == ["1", "3", "10", "mail"])
        #expect(pills().filter(\.isCurrent).map(\.name) == ["3"])
        #expect(pills { $0.workspaces = .current }.map(\.name) == ["3"])
    }

    @Test func anAppShowsOnceAndIsFocusedWhenOneOfItsWindowsIs() {
        let first = pills([("1", 7, false), ("1", 8, false), ("1", 7, true), ("10", 9, false)])[0]
        #expect(first.apps == [.init(pid: 7, isFocused: true), .init(pid: 8)] && first.hiddenApps == 0)
    }

    @Test func theAppsThatDoNotFitAreCounted() {
        let first = pills((1...6).map { ("1", Int32($0), false) })[0]
        #expect(first.apps.map(\.pid) == [1, 2, 3, 4] && first.hiddenApps == 2)
    }
}
