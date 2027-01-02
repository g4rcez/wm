import Testing
@testable import Core

@MainActor
struct SpaceSwitcherTests {
    @MainActor private final class Fake {
        var spaces: [UInt64] = [10, 11, 12, 13]
        var current: UInt64 = 10
        var swipes: [(Int32, Int32)] = []
        var jumps: [UInt64]?
        var now: UInt64 = 0
        var accept = true
        var dock: Int32? = 1

        func switcher(batch: Bool) -> SpaceSwitcher {
            SpaceSwitcher(
                currentSpace: { _ in self.current }, spaceIDs: { _ in self.spaces },
                jump: { _, to in
                    self.jumps?.append(to)
                    return self.jumps != nil
                },
                swipe: { from, to, _ in
                    self.swipes.append((from, to))
                    return self.accept
                }, clock: { self.now }, pollAutomatically: false, batchMovement: batch, dockProcess: { self.dock })
        }
    }

    @Test func aRequestOnTheCurrentSpaceDoesNothing() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        #expect(!switcher.request(10, on: "d"))
        #expect(fake.swipes.isEmpty)
    }

    @Test func batchedMovementGoesToTheTargetInOneSwipe() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        var landed = false
        #expect(switcher.request(13, on: "d") { landed = true })
        #expect(fake.swipes.count == 1)
        #expect(fake.swipes[0] == (1, 4))
        fake.current = 13
        switcher.poll()
        #expect(landed)
        #expect(!switcher.switching)
    }

    @Test func legacyMovementGoesOneDesktopAtATime() {
        let fake = Fake()
        let switcher = fake.switcher(batch: false)
        var landed = false
        switcher.request(12, on: "d") { landed = true }
        #expect(fake.swipes.map(\.1) == [2])
        fake.current = 11
        switcher.poll()
        #expect(fake.swipes.map(\.1) == [2, 3])
        #expect(!landed)
        fake.current = 12
        switcher.poll()
        #expect(landed)
    }

    @Test func aJumpGoesPastTheDesktopsBetween() {
        let fake = Fake()
        fake.jumps = []
        let switcher = fake.switcher(batch: false)
        var landed = false
        switcher.request(13, on: "d") { landed = true }
        #expect(fake.jumps == [13])
        #expect(switcher.destination(on: "d") == 13)
        fake.current = 13
        switcher.poll()
        #expect(landed)
        #expect(fake.jumps == [13])
        #expect(fake.swipes.isEmpty)
    }

    /// An app can take the shortcut for itself, and a later macOS can ignore it.
    @Test func aJumpThatDoesNotStartBecomesSwipes() {
        let fake = Fake()
        fake.jumps = []
        let switcher = fake.switcher(batch: false)
        var covered: [Bool] = []
        var landed = false
        switcher.onSteps = { covered.append($1) }
        switcher.request(12, on: "d") { landed = true }
        fake.now = SpaceSwitcher.jumpPatience
        switcher.poll()
        #expect(fake.swipes.isEmpty)
        fake.now += 1
        switcher.poll()
        #expect(fake.jumps == [12])
        #expect(fake.swipes.map(\.1) == [2])
        #expect(covered == [true])
        fake.current = 11
        switcher.poll()
        fake.current = 12
        switcher.poll()
        #expect(landed)
        #expect(fake.swipes.map(\.1) == [2, 3])
        #expect(covered == [true, false])
    }

    @Test func aStepToTheNextDesktopIsNotCovered() {
        let fake = Fake()
        let switcher = fake.switcher(batch: false)
        var covered: [Bool] = []
        switcher.onSteps = { covered.append($1) }
        switcher.request(11, on: "d")
        fake.current = 11
        switcher.poll()
        #expect(covered.isEmpty)
        #expect(!switcher.switching)
    }

    @Test func aNewRequestRetargetsWithoutPostingAgainWhileOneIsInFlight() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        switcher.request(12, on: "d")
        switcher.request(11, on: "d")
        #expect(fake.swipes.count == 1)
        #expect(switcher.target(on: "d") == 11)
        fake.current = 12
        switcher.poll()
        #expect(fake.swipes.count == 2)
        #expect(fake.swipes[1] == (3, 2))
    }

    @Test func aFailedSwipeEndsTheRequest() {
        let fake = Fake()
        fake.accept = false
        let switcher = fake.switcher(batch: true)
        var settled = false
        switcher.onSettled = { _ in settled = true }
        switcher.request(12, on: "d")
        #expect(settled)
        #expect(!switcher.switching)
    }

    @Test func aRequestThatNeverLandsIsGivenUpButStaysOwned() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        var settled = false
        switcher.onSettled = { _ in settled = true }
        switcher.request(12, on: "d")
        fake.now = 3_000_000_000
        switcher.poll()
        #expect(settled)
        #expect(switcher.target(on: "d") == nil)
        #expect(switcher.destination(on: "d") == 12)
        #expect(switcher.switching)
        fake.current = 12
        switcher.poll()
        #expect(!switcher.switching)
    }

    @Test func aNewDockVoidsTheFlight() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        var settled = false
        switcher.onSettled = { _ in settled = true }
        switcher.request(12, on: "d")
        fake.dock = 2
        switcher.poll()
        #expect(settled)
        #expect(!switcher.switching)
    }

    /// macOS can say for a moment that no Dock runs: the switch goes on, whenever that happens.
    @Test func aDockThatMacOSDoesNotListForAMomentKeepsTheFlight() {
        for missingAtPost in [true, false] {
            let fake = Fake()
            let switcher = fake.switcher(batch: true)
            var landed = false
            if missingAtPost { fake.dock = nil }
            switcher.request(12, on: "d") { landed = true }
            fake.dock = missingAtPost ? 1 : nil
            switcher.poll()
            #expect(switcher.switching)
            fake.dock = 1
            fake.current = 12
            switcher.poll()
            #expect(landed)
        }
    }

    @Test func aSpaceThatIsNotOnTheDisplayFails() {
        let fake = Fake()
        let switcher = fake.switcher(batch: true)
        var settled = false
        switcher.onSettled = { _ in settled = true }
        switcher.request(99, on: "d")
        #expect(settled)
        #expect(fake.swipes.isEmpty)
    }
}
