import Core
import Testing

struct PaletteProvidersTests {
    @Test func aPrefixPicksTheClipboard() {
        #expect(PaletteQuery.parse("; mail") == PaletteQuery(mode: .clipboard, text: "mail"))
    }

    @Test func theLastCopyIsFirstAndOnlyOnce() {
        var history = ClipboardHistory()
        for text in ["one", "two", "one"] { history.add(text) }
        #expect(history.items == ["one", "two"])
    }

    @Test func blankAndHugeTextsAreNotKept() {
        var history = ClipboardHistory()
        history.add(" \n ")
        history.add(String(repeating: "x", count: 100_001))
        #expect(history.items == [])
    }

    @Test func oldCopiesDropOut() {
        var history = ClipboardHistory()
        for number in 1...101 { history.add("copy \(number)") }
        #expect(history.items.count == 100)
        #expect(history.items.last == "copy 2")
    }

    @Test func aRowIsOneLine() {
        var history = ClipboardHistory()
        history.add("  first\n\tsecond")
        #expect(history.entries == [PaletteEntry(kind: .clipboard, title: "first second", detail: "2 lines", key: "0")])
    }
}
