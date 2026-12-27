import Core
import Testing

struct CycleTests {
    @Test func goesToTheNextItemAndAroundTheEnds() {
        #expect(nextInCycle(after: "a", in: ["a", "b", "c"]) == "b")
        #expect(nextInCycle(after: "c", in: ["a", "b", "c"]) == "a")
        #expect(nextInCycle(after: "a", in: ["a", "b", "c"], step: -1) == "c")
    }

    @Test func startsAtTheFirstItemFromOutsideTheList() {
        #expect(nextInCycle(after: LayoutKind.grid, in: [.scrolling, .master]) == .scrolling)
        #expect(nextInCycle(after: nil, in: [1, 2]) == 1)
        #expect(nextInCycle(after: 1, in: []) == nil)
    }
}
