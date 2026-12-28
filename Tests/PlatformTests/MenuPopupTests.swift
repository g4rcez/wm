import Foundation
import Testing
@testable import Platform

struct MenuPopupTests {
    /// An open menu runs the run loop inside `body`. When the main queue stopped meanwhile, the watchdog switched the event taps off, and
    /// no bind worked in `wm menu`.
    @MainActor @Test func theMainQueueAnswersWhileAMenuIsOpen() async {
        let answered = await withCheckedContinuation { continuation in
            runOutsideMainQueue {
                let answer = Answer()
                DispatchQueue.main.async { answer.came = true }
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                continuation.resume(returning: answer.came)
            }
        }
        #expect(answered)
    }

    @MainActor private final class Answer { var came = false }
}
