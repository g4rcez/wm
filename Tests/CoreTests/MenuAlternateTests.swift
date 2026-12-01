import Testing
@testable import Core

@Suite struct MenuAlternateTests {
    @Test(arguments: [
        // Restart after Restart…, and Log Out after Log Out…
        (key: "", modifiers: 10, previousKey: "", previousModifiers: 0),
        (key: "Q", modifiers: 3, previousKey: "Q", previousModifiers: 1),
    ])
    func anItemWithMoreModifiersOnTheSameKeyIsAnAlternate(key: String, modifiers: Int, previousKey: String, previousModifiers: Int) {
        #expect(isMenuAlternate(key: key, modifiers: modifiers, after: (previousKey, previousModifiers)))
    }

    @Test(arguments: [
        // Shut Down… after Restart, Restart… after Sleep, Lock Screen after a separator.
        (key: "", modifiers: 0, previousKey: "", previousModifiers: 10),
        (key: "", modifiers: 0, previousKey: "", previousModifiers: 0),
        (key: "Q", modifiers: 4, previousKey: "", previousModifiers: 0),
    ])
    func anotherItemIsNotAnAlternate(key: String, modifiers: Int, previousKey: String, previousModifiers: Int) {
        #expect(!isMenuAlternate(key: key, modifiers: modifiers, after: (previousKey, previousModifiers)))
    }
}
