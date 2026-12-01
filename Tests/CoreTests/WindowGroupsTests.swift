import CoreGraphics
import Testing
@testable import Core

struct WindowGroupsTests {
    @Test func aWindowIsInOneGroup() {
        var groups = WindowGroups()
        groups.add(1, to: "web")
        groups.add(1, to: "code")
        #expect(groups.group(of: 1) == "code")
        #expect(groups.members(of: "web") == [])
    }

    @Test func namesMustBeNewAndNotAWordOfFocus() {
        var groups = WindowGroups()
        let results = [
            groups.create("web"), groups.create("web"), groups.create(""), groups.add(1, to: "next"),
            groups.rename("web", to: "prev"), groups.rename("web", to: "docs"), groups.delete("web"), groups.delete("docs"),
        ]
        #expect(results == [true, false, false, false, false, true, false, true])
    }

    @Test func aDropMakesAGroupOrJoinsIt() {
        var groups = WindowGroups()
        groups.drop(2, onto: 1)
        #expect(groups.members(of: "Group 1") == [1, 2])
        groups.drop(3, onto: 2)
        #expect(groups.members(of: "Group 1") == [1, 2, 3])
        groups.drop(4, onto: 5)
        #expect(groups.members(of: "Group 2") == [5, 4])
        groups.drop(4, onto: 4)
        #expect(groups.group(of: 4) == "Group 2")
    }

    @Test func nextSkipsEmptyGroupsAndWraps() {
        var groups = WindowGroups()
        groups.add(1, to: "a")
        groups.create("empty")
        groups.add(2, to: "b")
        #expect(groups.next(after: "a", by: 1) == "b")
        #expect(groups.next(after: "b", by: 1) == "a")
        #expect(groups.next(after: "a", by: -1) == "b")
        #expect(groups.next(after: nil, by: 1) == "a")
        #expect(groups.next(after: nil, by: -1) == "b")
        #expect(groups.next(after: "empty", by: 1) == "b")
        #expect(WindowGroups().next(after: nil, by: 1) == nil)
    }

    @Test func relabelAndPruneFollowTheIds() {
        var groups = WindowGroups()
        groups.add(1, to: "a")
        groups.add(2, to: "a")
        groups.relabel([1: 2, 2: 1])
        #expect(groups.members(of: "a") == [2, 1])
        groups.prune(keeping: [1])
        #expect(groups.members(of: "a") == [1])
    }

    @Test func mergeMovesWindowsIntoTheOtherGroups() {
        var groups = WindowGroups()
        groups.add(1, to: "old")
        groups.add(2, to: "old")
        var saved = WindowGroups()
        saved.add(1, to: "new")
        groups.merge(saved)
        #expect(groups.members(of: "new") == [1])
        #expect(groups.members(of: "old") == [2])
    }

    @Test func theSidebarTakesAStripOfOneEdge() {
        let area = CGRect(x: 100, y: 20, width: 1000, height: 800)
        let left = sidebarFrames(in: area, width: 240, onRight: false)
        #expect(left.sidebar == CGRect(x: 100, y: 20, width: 240, height: 800))
        #expect(left.rest == CGRect(x: 340, y: 20, width: 760, height: 800))
        #expect(sidebarFrames(in: area, width: 240, onRight: true).sidebar.minX == 860)
        #expect(sidebarFrames(in: area, width: 900, onRight: false).rest.width == 500)
    }
}
