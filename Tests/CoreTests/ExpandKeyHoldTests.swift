import Testing
@testable import Core

/// wm, the event tap and an app, with the queue of macOS between them: an event reaches the app in the order in which it was posted.
@MainActor
private final class Desk {
    private enum Event { case user(Character), wm(String), fence }

    private(set) var app = ""
    private(set) var timerRuns = false
    /// What `handle` does with a key: a key that ends a trigger holds the next ones.
    var trigger: Character?
    var isTapOn = true
    private var queue: [Event] = []
    private(set) var hold: ExpandKeyHold<Character>!

    init() {
        hold = ExpandKeyHold(.init(
            handle: { [unowned self] key in
                if key == trigger { hold.hold() }
                return false
            },
            post: { [unowned self] in queue.append(.wm(String($0))) }, postFence: { [unowned self] in queue.append(.fence) },
            setTimer: { [unowned self] in timerRuns = $0 }))
    }

    func press(_ key: Character) { queue.append(.user(key)) }
    func post(_ text: String) { queue.append(.wm(text)) }
    var isEmpty: Bool { queue.isEmpty }

    /// The next event goes through the tap.
    func step() {
        guard !queue.isEmpty else { return }
        switch queue.removeFirst() {
        case .user(let key):
            if isTapOn, hold.take(key) { return }
            app.append(key)
        case .wm(let text): app += text
        case .fence: if isTapOn { hold.fencePassed() }
        }
    }

    func drain() { while !isEmpty { step() } }
}

@MainActor
@Suite("Text expansion: keys that wait")
struct ExpandKeyHoldTests {
    @Test func withoutAHoldAKeyGoesToTheApp() {
        let desk = Desk()
        desk.press("a")
        desk.drain()
        #expect(desk.app == "a")
    }

    /// Every order in which three keys of the user, the replacement and the events of macOS can meet.
    @Test func theKeysOfTheUserAlwaysComeAfterTheReplacementAndInTheirOrder() {
        var runs = 0
        // Each digit is one thing that happens next: the user presses a key, wm does its next step, or an event goes through.
        for schedule in 0..<59_049 {
            let desk = Desk()
            desk.hold.hold()
            var keys = Array("abc"), steps = 0, rest = schedule
            for _ in 0..<10 {
                switch rest % 3 {
                case 0: if !keys.isEmpty { desk.press(keys.removeFirst()) }
                case 1:
                    if steps == 0 { desk.post("REPLACED") } else if steps == 1 { desk.hold.release() }
                    steps += 1
                default: desk.step()
                }
                rest /= 3
            }
            if steps == 0 { desk.post("REPLACED") }
            if steps < 2 { desk.hold.release() }
            keys.forEach(desk.press)
            desk.drain()
            if desk.app != "REPLACEDabc" || desk.hold.take("x") || desk.timerRuns { Issue.record("schedule \(schedule): \(desk.app)"); return }
            runs += 1
        }
        #expect(runs == 59_049)
    }

    /// `b` ends another trigger while the keys are replayed: `c` waits for that expansion too.
    @Test func aKeyThatWaitedCanStartTheNextExpansion() {
        let desk = Desk()
        desk.trigger = "b"
        desk.hold.hold()
        "abc".forEach(desk.press)
        desk.drain()
        desk.post("1")
        desk.hold.release()
        desk.drain()
        #expect(desk.app == "1ab")
        desk.trigger = nil
        desk.post("2")
        desk.hold.release()
        desk.drain()
        #expect(desk.app == "1ab2c")
    }

    @Test func aSecondHoldKeepsTheKeysOfTheFirst() {
        let desk = Desk()
        desk.hold.hold()
        desk.press("a")
        desk.drain()
        desk.hold.release()
        desk.hold.hold()
        desk.drain()
        #expect(desk.app == "")
        desk.hold.release()
        desk.drain()
        #expect(desk.app == "a")
    }

    /// A command that takes long: the limit gives the keys to the app, in order, and the hold ends.
    @Test func theLimitLetsTheKeysGo() {
        let desk = Desk()
        desk.hold.hold()
        "ab".forEach(desk.press)
        desk.drain()
        desk.hold.timeOut()
        desk.press("c")
        desk.drain()
        #expect(desk.app == "abc")
        #expect(!desk.hold.take("x"))
    }

    /// The tap is off, so the fence never comes back. No key may be lost or stuck.
    @Test func whenTheFenceIsLostTheLimitEndsTheHold() {
        let desk = Desk()
        desk.hold.hold()
        "ab".forEach(desk.press)
        desk.drain()
        desk.isTapOn = false
        desk.hold.release()
        desk.drain()
        #expect(desk.app == "")
        desk.hold.timeOut()
        desk.drain()
        #expect(desk.app == "ab")
        #expect(!desk.hold.take("x"))
    }

    @Test func aReleaseOrAFenceWithoutAHoldDoesNothing() {
        let desk = Desk()
        desk.hold.release()
        desk.hold.fencePassed()
        #expect(desk.isEmpty && !desk.timerRuns)
    }
}

struct ExpandInsertionTests {
    private func options(_ backend: ExpandBackend = .auto) -> ExpandOptions {
        var options = ExpandOptions()
        options.backend = backend
        options.clipboardThreshold = 5
        return options
    }

    @Test func shortTextIsTypedAndTheRestIsPasted() {
        #expect(!ExpandInsertion("12345", options: options()).pastes)
        #expect(ExpandInsertion("123456", options: options()).pastes)
        #expect(ExpandInsertion("1\n2", options: options()).pastes)
    }

    @Test func theSeparatorIsNotALineOfTheText() {
        #expect(ExpandInsertion("the", separator: "\n", options: options()) == ExpandInsertion("the\n", backend: .inject, options: options()))
    }

    @Test func theMatchChoosesBeforeTheOptions() {
        #expect(!ExpandInsertion("1\n2", backend: .inject, options: options(.clipboard)).pastes)
        #expect(ExpandInsertion("1", options: options(.clipboard)).pastes)
        #expect(!ExpandInsertion("123456", options: options(.inject)).pastes)
    }

    @Test func theCursorGoesBackOverTheSeparatorToo() {
        let insertion = ExpandInsertion("a$|$b\r\nc", separator: " ", options: options())
        #expect(insertion.text == "ab\nc ")
        #expect(insertion.back == 4)
    }
}

struct ExpandSearchTests {
    private let names = ["Generate UUIDv7 ;uuid", "Emoji: Heart ;s2", "My blog ;blog"]

    @Test func theBestMatchIsFirst() {
        #expect(expandSearch("uuid", in: names) == [0])
        #expect(expandSearch("blog", in: names).first == 2)
        #expect(expandSearch("zzz", in: names) == [])
    }

    @Test func anEmptyQueryKeepsTheOrder() {
        #expect(expandSearch("", in: names) == [0, 1, 2])
    }
}
