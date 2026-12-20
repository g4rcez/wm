import Testing
@testable import Core

@Suite("Window card")
struct WindowCardTests {
    // MARK: Keys

    @Test func aDigitSendsTheWindowToThatWorkspace() {
        #expect(CardKeys.action(forKey: "3") == .sendToWorkspace("3"))
        #expect(CardKeys.action(forKey: "0") == .sendToWorkspace("0"))
        #expect(CardKeys.action(forKey: "3").command == ["window", "send", "workspace", "3", "--stay"])
    }

    @Test func thePlusKeySendsItToAnEmptyWorkspace() {
        #expect(CardKeys.action(forKey: "equal") == .sendToEmptyWorkspace)
        #expect(CardKeys.action(forKey: "equal").command == ["window", "send", "workspace", "empty", "--stay"])
    }

    @Test func theLettersToggleAndTheArrowsSwap() {
        #expect(CardKeys.action(forKey: "f").command == ["window", "float"])
        #expect(CardKeys.action(forKey: "s").command == ["window", "sticky"])
        #expect(CardKeys.action(forKey: "m").command == ["window", "fullscreen"])
        #expect(CardKeys.action(forKey: "p").command == ["window", "pip", "toggle"])
        #expect(CardKeys.action(forKey: "left").command == ["swap", "left"])
        #expect(CardKeys.action(forKey: "down").command == ["swap", "down"])
    }

    @Test func anyOtherKeyClosesTheCard() {
        for key in ["esc", "x", "enter", "space", "tab", "a"] {
            #expect(CardKeys.action(forKey: key) == .close, "\(key)")
        }
        #expect(CardAction.close.command == nil)
    }

    // MARK: Hold

    @Test func holdingOnlyTheModifiersArmsTheTimerAndItOpensTheCard() {
        var hold = CardHold(required: [.alt, .shift])
        #expect(hold.flagsChanged([.alt]) == .none)
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
        #expect(hold.timerFired() == .open)
    }

    @Test func anotherModifierOrALetGoCancels() {
        var hold = CardHold(required: [.alt, .shift])
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
        #expect(hold.flagsChanged([.alt, .shift, .cmd]) == .cancel)
        #expect(hold.timerFired() == .none)
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
        #expect(hold.flagsChanged([.alt]) == .cancel)
    }

    @Test func aKeyBeforeTheTimerIsAChordAndDoesNotOpenTheCard() {
        var hold = CardHold(required: [.alt, .shift])
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
        #expect(hold.keyDown() == .cancel)
        #expect(hold.timerFired() == .none)
        // Still holding the same modifiers: no new arm until they change.
        #expect(hold.flagsChanged([.alt, .shift]) == .none)
        #expect(hold.flagsChanged([.alt]) == .none)
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
    }

    @Test func releasingTheModifiersClosesTheCard() {
        var hold = CardHold(required: [.alt, .shift])
        _ = hold.flagsChanged([.alt, .shift])
        #expect(hold.timerFired() == .open)
        #expect(hold.flagsChanged([.alt]) == .release)
        #expect(hold.flagsChanged([]) == .none)
    }

    @Test func aCardThatClosedItselfDoesNotOpenAgainWhileTheModifiersStayDown() {
        var hold = CardHold(required: [.alt, .shift])
        _ = hold.flagsChanged([.alt, .shift])
        _ = hold.timerFired()
        hold.closed()
        #expect(hold.flagsChanged([.alt, .shift]) == .none)
        #expect(hold.flagsChanged([]) == .none)
        #expect(hold.flagsChanged([.alt, .shift]) == .arm)
    }

    @Test func noModifiersMeansTheHoldIsOff() {
        var hold = CardHold(required: [])
        #expect(hold.flagsChanged([]) == .none)
        #expect(hold.flagsChanged([.alt]) == .none)
        #expect(hold.timerFired() == .none)
    }

    @Test func aModifierIsNamedInTheWaysOfTheKeyboard() {
        #expect(CardModifier(word: "Option") == .alt)
        #expect(CardModifier(word: "control") == .ctrl)
        #expect(CardModifier(word: "command") == .cmd)
        #expect(CardModifier(word: "hyper") == nil)
    }
}
