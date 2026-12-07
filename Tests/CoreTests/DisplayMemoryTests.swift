import Testing
@testable import Core

struct DisplayMemoryTests {
    @Test func aDisplayThatComesBackGetsItsWorkspace() {
        var memory = DisplayMemory()
        memory.lost(7, workspace: "3")
        #expect(memory.returning(7, shown: ["1"]) == "3")
    }

    @Test func aWorkspaceThatAnotherMonitorShowsIsNotTaken() {
        var memory = DisplayMemory()
        memory.lost(7, workspace: "3")
        #expect(memory.returning(7, shown: ["1", "3"]) == nil)
    }

    @Test func aDisplayThatWasNeverLostHasNothingToReturn() {
        var memory = DisplayMemory()
        memory.lost(7, workspace: "3")
        #expect(memory.returning(8, shown: []) == nil)
    }

    @Test func aWorkspaceOfALeavingDisplayIsHandedOver() {
        #expect(DisplayMemory.handover(leaving: ["3"], keep: ["1"]) == ["3"])
    }

    @Test func aWorkspaceThatAStayingDisplayShowsIsNotHandedOver() {
        #expect(DisplayMemory.handover(leaving: ["3", "4"], keep: ["1", "3"]) == ["4"])
    }

    @Test func theHandoverFollowsTheOrderOfTheLeavingDisplays() {
        #expect(DisplayMemory.handover(leaving: ["5", "2", "9"], keep: []) == ["5", "2", "9"])
    }

    @Test func nothingIsHandedOverWhenNoDisplayLeaves() {
        #expect(DisplayMemory.handover(leaving: [], keep: ["1", "2"]).isEmpty)
    }

    @Test func aWorkspaceIsHandedOverOnce() {
        #expect(DisplayMemory.handover(leaving: ["3", "3"], keep: []) == ["3"])
    }

    @Test func theEntryIsUsedOnce() {
        var memory = DisplayMemory()
        memory.lost(7, workspace: "3")
        _ = memory.returning(7, shown: [])
        #expect(memory.returning(7, shown: []) == nil)
    }
}
