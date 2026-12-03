import Foundation
import Testing

@testable import Platform

struct EnhancedInterfaceTests {
    private final class Writes: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Bool] = []
        func add(_ value: Bool) { lock.withLock { values.append(value) } }
        var all: [Bool] { lock.withLock { values } }

        /// The restore runs on a utility queue, which a busy machine starts late: wait for the write, not for a fixed time.
        func wait(for count: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(30)
            while all.count < count, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    @Test func staysOffForTheWholeAnimationAndComesBackAfterIt() async throws {
        let writes = Writes()
        let interface = EnhancedInterface(restoreDelay: 0.2, read: { true }, write: { writes.add($0) })
        for _ in 0..<5 {
            interface.pause()
            interface.resume()
        }
        #expect(writes.all == [false])
        try await writes.wait(for: 2)
        #expect(writes.all == [false, true])
    }

    @Test func doesNotComeBackWhileAFrameIsBeingWritten() async throws {
        let writes = Writes()
        let interface = EnhancedInterface(restoreDelay: 0.05, read: { true }, write: { writes.add($0) })
        interface.pause()
        interface.resume()
        interface.pause()
        try await Task.sleep(for: .seconds(0.3))
        #expect(writes.all == [false])
        interface.resume()
        try await writes.wait(for: 2)
        #expect(writes.all == [false, true])
    }

    @Test func leavesAnAppWithoutItAlone() async throws {
        let writes = Writes()
        let interface = EnhancedInterface(restoreDelay: 0.05, read: { false }, write: { writes.add($0) })
        interface.pause()
        interface.resume()
        try await Task.sleep(for: .seconds(0.2))
        #expect(writes.all.isEmpty)
    }

    @Test func isOnForOneMoveThatTheAppDrawsAndThenAsBefore() {
        for before in [true, false] {
            let writes = Writes()
            let interface = EnhancedInterface(read: { before }, write: { writes.add($0) })
            var during: [Bool] = []
            interface.animated { during = writes.all }
            #expect(during == [true])
            #expect(writes.all == [true, before])
        }
    }

    @Test func staysOffAfterAMoveThatTheAppDrawsWhileFramesAreWritten() {
        let writes = Writes()
        let interface = EnhancedInterface(restoreDelay: 60, read: { true }, write: { writes.add($0) })
        interface.pause()
        interface.animated {}
        #expect(writes.all == [false, true, false])
        interface.resume()
        interface.restore()
        interface.restore()
        #expect(writes.all == [false, true, false, true])
    }
}
