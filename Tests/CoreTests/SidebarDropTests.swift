import Testing
@testable import Core

struct SidebarDropTests {
    /// Windows 1 and 2 are in "web"; 3 and 4 are in no group.
    private let groups: WindowGroups = {
        var groups = WindowGroups()
        groups.add(1, to: "web")
        groups.add(2, to: "web")
        return groups
    }()

    private func drop(_ window: WindowID, on item: SidebarItem, from workspace: String = "a") -> SidebarDrop? {
        SidebarDrop.of(window, from: workspace, on: item, shown: "a", groups: groups)
    }

    @Test func aDropOnAWindowJoinsItsGroupOrMakesOne() {
        #expect(drop(3, on: .window(1)) == .join("web"))
        #expect(drop(3, on: .window(4)) == .pair(4, group: "Group 1"))
        #expect(drop(1, on: .window(2)) == nil)
        #expect(drop(3, on: .window(3)) == nil)
    }

    @Test func aDropOnARow() {
        #expect(drop(3, on: .group("web")) == .join("web"))
        #expect(drop(1, on: .group("web")) == nil)
        #expect(drop(1, on: .ungrouped) == .leave("web"))
        #expect(drop(3, on: .ungrouped) == nil)
        #expect(drop(3, on: .newGroup) == .start("Group 1"))
        #expect(drop(3, on: .workspace("b")) == .send("b"))
        #expect(drop(3, on: .workspace("a")) == nil)
    }

    @Test func aWindowOfAnotherWorkspaceComesToTheShownOne() {
        #expect(drop(9, on: .ungrouped, from: "b") == .send("a"))
        #expect(drop(9, on: .group("web"), from: "b") == .join("web"))
        #expect(drop(9, on: .workspace("a"), from: "b") == .send("a"))
        #expect(drop(9, on: .workspace("b"), from: "b") == nil)
    }

    @Test func applyChangesTheGroupsAsAnnounced() {
        var changed = groups
        drop(3, on: .window(4))?.apply(to: &changed, window: 3)
        #expect(changed.members(of: "Group 1") == [4, 3])
        drop(1, on: .ungrouped)?.apply(to: &changed, window: 1)
        #expect(changed.members(of: "web") == [2])
    }
}
