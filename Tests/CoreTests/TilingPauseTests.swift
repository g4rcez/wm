import Testing
@testable import Core

@Suite("TilingPause")
struct TilingPauseTests {
    @Test func startsRunning() {
        #expect(!TilingPause().isPaused)
    }

    @Test func aPauseOfTheUserStaysUntilTheUserResumes() {
        var state = TilingPause()
        state.pause()
        state.displays(onlyBuiltin: true, enabled: true)
        state.displays(onlyBuiltin: false, enabled: true)
        #expect(state.isPaused)
        state.resume()
        #expect(!state.isPaused)
    }

    @Test func onlyTheBuiltinDisplayPausesAndAnExternalDisplayResumes() {
        var state = TilingPause()
        state.displays(onlyBuiltin: false, enabled: true)
        #expect(!state.isPaused)
        state.displays(onlyBuiltin: true, enabled: true)
        #expect(state.isPaused)
        state.displays(onlyBuiltin: false, enabled: true)
        #expect(!state.isPaused)
    }

    @Test func aManualPauseIsNeverOverriddenWhenTheDisplayReturns() {
        var state = TilingPause()
        state.displays(onlyBuiltin: true, enabled: true)
        state.pause()
        state.displays(onlyBuiltin: false, enabled: true)
        #expect(state.isPaused)
        #expect(state.manual)
        #expect(!state.auto)
    }

    @Test func theSettingOffNeverPauses() {
        var state = TilingPause()
        state.displays(onlyBuiltin: true, enabled: false)
        #expect(!state.isPaused)
        state.displays(onlyBuiltin: true, enabled: true)
        #expect(state.isPaused)
        // Turning it off in the config resumes.
        state.displays(onlyBuiltin: true, enabled: false)
        #expect(!state.isPaused)
    }

    @Test func resumingByHandKeepsItResumedUntilAnExternalDisplayHasComeAndGone() {
        var state = TilingPause()
        state.displays(onlyBuiltin: true, enabled: true)
        state.resume()
        #expect(!state.isPaused)
        // A reload of the config, or any change of the screen settings, does not pause again.
        state.displays(onlyBuiltin: true, enabled: true)
        #expect(!state.isPaused)
        state.displays(onlyBuiltin: false, enabled: true)
        state.displays(onlyBuiltin: true, enabled: true)
        #expect(state.isPaused)
    }

    @Test func resumingWhenNothingIsPausedDoesNotBlockTheNextPause() {
        var state = TilingPause()
        state.resume()
        state.displays(onlyBuiltin: true, enabled: true)
        #expect(state.isPaused)
    }
}
