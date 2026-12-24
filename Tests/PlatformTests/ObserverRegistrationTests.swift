import ApplicationServices
import Testing
@testable import Platform

struct ObserverRegistrationTests {
    @Test func anAppThatAnswersIsAskedOnce() {
        var registration = ObserverRegistration(["created", "focused"])
        var asked: [String] = []
        let wait = registration.attempt { asked.append($0); return .success }
        #expect(wait == nil)
        #expect(asked == ["created", "focused"])
    }

    // An app that has just started: its windows never showed up, because wm asked only once.
    @Test func anAppThatIsNotReadyIsAskedAgainForWhatIsMissing() {
        var registration = ObserverRegistration(["created", "focused"])
        #expect(registration.attempt { _ in .cannotComplete } == 0.1)
        #expect(registration.attempt { $0 == "created" ? .success : .cannotComplete } == 0.2)
        #expect(registration.missing == ["focused"])
        var asked: [String] = []
        #expect(registration.attempt { asked.append($0); return .success } == nil)
        #expect(asked == ["focused"])
    }

    @Test func aNotificationThatTheAppDoesNotHaveIsNotAskedForAgain() {
        var registration = ObserverRegistration(["created"])
        #expect(registration.attempt { _ in .notificationUnsupported } == nil)
        #expect(registration.missing == [])
    }
}
