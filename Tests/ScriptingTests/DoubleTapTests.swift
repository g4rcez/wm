import Testing
@testable import Scripting

@Suite("DoubleTap")
struct DoubleTapTests {
    /// The modifiers and the time of each change; what the last one returned.
    private func play(_ changes: [(Modifiers, Double)]) -> [Modifiers?] {
        var tap = DoubleTap()
        return changes.map { tap.flagsChanged($0.0, time: $0.1, interval: 0.5) }
    }

    @Test func twoQuickTapsFireWhenTheSecondComesUp() {
        #expect(play([(.option, 0), ([], 0.1), (.option, 0.2), ([], 0.3)]) == [nil, nil, nil, .option])
    }

    @Test func aThirdTapDoesNotFireAgain() {
        #expect(play([(.shift, 0), ([], 0.1), (.shift, 0.2), ([], 0.3), (.shift, 0.35), ([], 0.4)]).compactMap(\.self) == [.shift])
    }

    @Test(arguments: [
        [(.option, 0), ([], 0.1), (.option, 0.7), ([], 0.8)],
        [(.shift, 0), ([], 0.1), (.shift, 0.2), ([], 0.9)],
        [(.option, 0), ([], 0.1), (.shift, 0.2), ([], 0.3)],
        [(.option, 0), ([.option, .shift], 0.05), ([], 0.1), (.option, 0.2), ([], 0.3)],
    ] as [[(Modifiers, Double)]])
    func slowHeldOrMixedTapsDoNotFire(changes: [(Modifiers, Double)]) {
        #expect(play(changes).allSatisfy { $0 == nil })
    }

    @Test func aKeyBetweenTheTapsCancels() {
        var tap = DoubleTap()
        _ = tap.flagsChanged(.shift, time: 0, interval: 0.5)
        tap.cancel()
        _ = tap.flagsChanged([], time: 0.1, interval: 0.5)
        _ = tap.flagsChanged(.shift, time: 0.2, interval: 0.5)
        #expect(tap.flagsChanged([], time: 0.3, interval: 0.5) == nil)
    }

    @Test(arguments: [("Option+Option", "alt-alt"), ("Shift+Shift", "shift-shift"), ("cmd-command", "cmd-cmd"), ("ctrl-ctrl>h", "ctrl-ctrl>h")])
    func aDoubleTapIsAChord(text: String, canonical: String) throws {
        let chords = try parseChordSequence(text)
        #expect(chords[0].isDoubleTap)
        #expect(chords.map(\.description).joined(separator: ">") == canonical)
        #expect(try parseChordSequence(canonical) == chords)
    }

    @Test(arguments: ["shift-alt", "cmd-alt-alt", "hyper-hyper", "alt"])
    func otherModifiersAloneAreNotChords(text: String) {
        #expect(throws: ChordError.self) { try parseChordSequence(text) }
    }

    @Test(arguments: [Shortcut(keys: "alt-alt", action: "x", release: true), Shortcut(keys: "alt-alt", action: "x", longPress: .on),
                      Shortcut(keys: "alt-alt", action: "x", repeating: true)])
    func aDoubleTapHasNoHoldOrRelease(shortcut: Shortcut) {
        let error = #expect(throws: ConfigError.self) { try shortcut.validate() }
        #expect(error?.message.contains("is a double tap") == true)
    }

    @Test func aDoubleTapIsNotAKeyToType() {
        #expect(throws: ConfigError.self) { try Shortcut(keys: "alt-h", remap: "alt-alt").validate() }
    }

    @Test func itIsDrawnAsTwoSymbols() throws {
        #expect(WhichKey.display(.doubleTap(of: .option)) == "⌥⌥")
    }
}
