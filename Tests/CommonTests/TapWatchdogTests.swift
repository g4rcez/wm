import Testing

@testable import Common

struct TapWatchdogTests {
    @Test func aHealthyMainThreadKeepsTheTaps() {
        #expect(TapWatchdog.action(secondsSinceBeat: 0.4, trusted: true, suspended: false) == .keep)
        #expect(TapWatchdog.action(secondsSinceBeat: TapWatchdog.silenceLimit, trusted: true, suspended: false) == .keep)
    }

    @Test func aSilentMainThreadSuspendsTheTaps() {
        #expect(TapWatchdog.action(secondsSinceBeat: TapWatchdog.silenceLimit + 0.1, trusted: true, suspended: false) == .suspend)
    }

    @Test func aMissingPermissionSuspendsTheTapsEvenWhenTheMainThreadAnswers() {
        #expect(TapWatchdog.action(secondsSinceBeat: 0.1, trusted: false, suspended: false) == .suspend)
    }

    @Test func suspendedTapsWaitWhileTheCauseLasts() {
        #expect(TapWatchdog.action(secondsSinceBeat: 5, trusted: true, suspended: true) == .keep)
        #expect(TapWatchdog.action(secondsSinceBeat: 0.1, trusted: false, suspended: true) == .keep)
    }

    @Test func suspendedTapsComeBackWhenTheMainThreadAnswersWithThePermission() {
        #expect(TapWatchdog.action(secondsSinceBeat: 0.2, trusted: true, suspended: true) == .resume)
    }
}
