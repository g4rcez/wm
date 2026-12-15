import Testing
@testable import Core

struct OpeningRuleCheckTests {
    @Test func aWindowFloatedOnATransientTitleTilesWhenTheTitleSettles() {
        #expect(OpeningRuleCheck.revisedFloat(opened: true, now: false, current: true, elapsed: 0.5) == false)
    }

    @Test func aWindowTiledOnATransientTitleFloatsWhenTheTitleSettles() {
        #expect(OpeningRuleCheck.revisedFloat(opened: false, now: true, current: false, elapsed: 1) == true)
    }

    @Test func aWindowThatKeepsMatchingItsRuleStaysAsItWas() {
        #expect(OpeningRuleCheck.revisedFloat(opened: true, now: true, current: true, elapsed: 0.5) == nil)
        #expect(OpeningRuleCheck.revisedFloat(opened: false, now: false, current: false, elapsed: 0.5) == nil)
    }

    @Test func aWindowTheUserChangedIsLeftAlone() {
        // It opened floating, the user tiled it, and the title then changes: the choice of the user wins.
        #expect(OpeningRuleCheck.revisedFloat(opened: true, now: false, current: false, elapsed: 1) == nil)
        #expect(OpeningRuleCheck.revisedFloat(opened: false, now: true, current: true, elapsed: 1) == nil)
    }

    @Test func aTitleThatChangesLateDoesNotMoveAWindow() {
        #expect(OpeningRuleCheck.revisedFloat(opened: true, now: false, current: true, elapsed: OpeningRuleCheck.window) == false)
        #expect(OpeningRuleCheck.revisedFloat(opened: true, now: false, current: true, elapsed: OpeningRuleCheck.window + 0.1) == nil)
    }
}
