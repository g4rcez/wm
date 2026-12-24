import Testing
@testable import Platform

struct TextInjectorTests {
    /// macOS cuts the text of one key event after 20 UTF-16 units, and a character must not be cut in two.
    @Test func textIsCutBetweenCharacters() {
        #expect(TextInjector.pieces(of: "1234567890123456789👍🏾é") == ["1234567890123456789", "👍🏾é"])
        #expect(TextInjector.pieces(of: "") == [])
    }
}
