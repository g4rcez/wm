import Testing
@testable import Core

@Suite("MissingWindow")
struct MissingWindowTests {
    @Test func aWindowOnAnotherSpaceIsKept() {
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .elsewhere, goneFor: 0))
    }

    @Test func aWindowOnAnotherSpaceIsKeptWhateverTheOtherAnswersAre() {
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: false, place: .elsewhere, goneFor: 0))
        #expect(!shouldForgetMissingWindow(appUnreadable: true, appHidden: false, inSystemList: true, place: .elsewhere, goneFor: 0))
    }

    @Test func aClosedWindowIsForgotten() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: false, place: .gone, goneFor: 0))
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .gone, goneFor: spaceTransitionGrace))
    }

    @Test func aWindowOfAnAppThatCouldNotBeReadIsKeptWhileTheSystemStillHasIt() {
        #expect(!shouldForgetMissingWindow(appUnreadable: true, appHidden: false, inSystemList: true, place: .here, goneFor: 0))
        #expect(!shouldForgetMissingWindow(appUnreadable: true, appHidden: false, inSystemList: true, place: .unknown, goneFor: 0))
    }

    @Test func aWindowOfAnAppThatCouldNotBeReadIsForgottenWhenTheSystemLostIt() {
        #expect(shouldForgetMissingWindow(appUnreadable: true, appHidden: false, inSystemList: false, place: .gone, goneFor: 0))
    }

    @Test func anUnlistedWindowOfAShownAppOnTheActiveSpaceIsKeptForTheGrace() {
        // A Chromium browser can leave a window out of its list for a moment: forgetting it then loses its workspace.
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .here, goneFor: 0))
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .here, goneFor: spaceTransitionGrace - 0.1))
    }

    @Test func anUnlistedWindowOfAShownAppOnTheActiveSpaceIsForgottenAfterTheGrace() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .here, goneFor: spaceTransitionGrace))
    }

    @Test func aWindowTheSystemLostOnTheActiveSpaceGetsNoGrace() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: false, place: .here, goneFor: 0))
    }

    @Test(arguments: [WindowPlace.here, .elsewhere, .gone, .unknown])
    func aWindowOfAHiddenAppIsKeptWhileTheSystemStillHasIt(place: WindowPlace) {
        #expect(!shouldForgetMissingWindow(
            appUnreadable: false, appHidden: true, inSystemList: true, place: place, goneFor: spaceTransitionGrace))
    }

    @Test func aWindowOfAHiddenAppIsForgottenWhenTheSystemLostIt() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: true, inSystemList: false, place: .gone, goneFor: 0))
    }

    @Test func withoutThePrivateFunctionsTheOldRuleHolds() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .unknown, goneFor: 0))
    }

    @Test func aWindowOnItsWayBetweenSpacesIsKept() {
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .gone, goneFor: 0))
        #expect(!shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .gone, goneFor: spaceTransitionGrace - 0.1))
    }

    @Test func aWindowThatStaysOnNoSpaceIsForgotten() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: true, place: .gone, goneFor: spaceTransitionGrace))
    }

    @Test func aWindowThatTheSystemLostGetsNoGrace() {
        #expect(shouldForgetMissingWindow(appUnreadable: false, appHidden: false, inSystemList: false, place: .gone, goneFor: 0))
    }
}
