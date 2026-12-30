import Foundation
import Testing
@testable import Core

struct PaletteMemoryTests {
    private func app(_ name: String) -> PaletteEntry { PaletteEntry(kind: .apps, title: name, key: name, id: name) }
    private func day(_ number: Double) -> Date { Date(timeIntervalSince1970: number * 86400) }

    @Test func aSearchThatFoundAnEntryBeforePutsItFirstAmongEquals() {
        let entries = [app("Safari"), app("Safe Exam"), app("Disk Safe")]
        let query = PaletteQuery(mode: .all, text: "saf")
        var memory = PaletteMemory()
        #expect(rank(entries, query: query, memory: memory).map(\.title) == ["Safari", "Safe Exam", "Disk Safe"])
        memory.record("Safe Exam", search: "Safe e")
        memory.record("Disk Safe", search: "saf")
        // Disk Safe does not start with the text: the memory does not lift it over those that do.
        #expect(rank(entries, query: query, memory: memory).map(\.title) == ["Safe Exam", "Safari", "Disk Safe"])
        #expect(!memory.knows("Safe Exam", search: "exam"))
    }

    @Test func theLastUsedComeFirstAndForgetKeepsTheFavorites() {
        var memory = PaletteMemory()
        for (index, name) in ["a", "b", "c"].enumerated() { memory.record(name, search: "", at: day(Double(index))) }
        memory.record("a", search: "", at: day(9))
        #expect(memory.recent == ["a", "c", "b"])
        memory.toggleFavorite("b")
        memory.forget()
        #expect(memory.recent.isEmpty && memory.favorites == ["b"])
        memory.toggleFavorite("b")
        #expect(memory.favorites.isEmpty)
    }

    @Test func theMemoryHasLimits() {
        var memory = PaletteMemory()
        for index in 0..<300 { memory.record("app \(index)", search: "", at: day(Double(index))) }
        #expect(memory.recent.count == PaletteMemory.maxUses && memory.recent.last == "app 100")
        for index in 0..<20 { memory.record("x", search: "search \(index)") }
        #expect(memory.uses["x"]?.searches.count == PaletteMemory.maxSearches)
        for index in 0..<9 { memory.toggleFavorite("\(index)") }
        let added = memory.toggleFavorite("one too many")
        #expect(!added && memory.favorites.count == 9)
    }

    @Test func theHomeListHasTheFavoritesTheRecentOnesAndTheRunningApps() {
        let window = PaletteEntry(kind: .windows, title: "zsh", key: "7")
        let listed = [app("Mail"), app("Terminal"), window, app("Notes")]
        let others = [app("Maps"), PaletteEntry(kind: .commands, title: "overview", key: "run:overview", id: "command:overview")]
        var memory = PaletteMemory()
        for name in ["Mail", "Terminal", "Gone"] { memory.toggleFavorite(name) }
        for name in ["Notes", "Maps", "command:overview"] { memory.record(name, search: "") }
        let home = paletteHome(listed, others: others, memory: memory)
        #expect(home.filter { $0.section == "Favorites" }.map(\.entry.title) == ["Mail", "Terminal"])
        // Notes runs: it is in the list below already.
        #expect(Set(home.filter { $0.section == "Recent" }.map(\.entry.title)) == ["Maps", "overview"])
        #expect(home.filter { $0.section == "Apps & Windows" }.map(\.entry.title) == ["Terminal", "zsh", "Notes"])
    }

    @Test func theKindOfTheBestMatchIsTheFirstSection() {
        let entry = { (kind: PaletteMode, title: String) in PaletteEntry(kind: kind, title: title, key: title) }
        let found = [entry(.tabs, "1"), entry(.apps, "2"), entry(.tabs, "3"), entry(.tabs, "4"), entry(.apps, "5")]
        #expect(paletteSections(found, limit: 2).map(\.title) == ["1", "3", "2", "5"])
    }
}
