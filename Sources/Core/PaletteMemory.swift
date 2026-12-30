import Foundation

/// What the palette remembers of the apps and the commands that you run in it: the favorites, when each one ran last, and the searches
/// that found it.
public struct PaletteMemory: Codable, Equatable, Sendable {
    /// The favorites have the keys Cmd-1 to Cmd-9.
    public static let maxFavorites = 9
    public static let maxRecent = 5
    /// Only the start of a search is kept, and only the last searches of an entry.
    static let searchLength = 12
    static let maxSearches = 8
    static let maxUses = 200

    struct Use: Codable, Equatable, Sendable {
        var last: Date
        var searches: [String] = []
    }

    public private(set) var favorites: [String] = []
    var uses: [String: Use] = [:]

    public init() {}

    static func key(_ search: String) -> String {
        String(search.trimmingCharacters(in: .whitespaces).lowercased().prefix(searchLength))
    }

    /// The entry `id` ran, found with `search`.
    public mutating func record(_ id: String, search: String, at date: Date = Date()) {
        guard !id.isEmpty else { return }
        var use = uses[id] ?? Use(last: date)
        use.last = date
        let key = Self.key(search)
        if !key.isEmpty { use.searches = Array(([key] + use.searches.filter { $0 != key }).prefix(Self.maxSearches)) }
        uses[id] = use
        if uses.count > Self.maxUses, let oldest = uses.min(by: { $0.value.last < $1.value.last })?.key { uses[oldest] = nil }
    }

    /// The entries that ran last, the newest first.
    public var recent: [String] {
        uses.sorted { ($1.value.last, $0.key) < ($0.value.last, $1.key) }.map(\.key)
    }

    /// Whether `search`, or a longer search that starts with it, found this entry before.
    public func knows(_ id: String, search: String) -> Bool {
        let key = Self.key(search)
        return !key.isEmpty && uses[id]?.searches.contains { $0.hasPrefix(key) } == true
    }

    /// `false`: the list is full.
    @discardableResult
    public mutating func toggleFavorite(_ id: String) -> Bool {
        if let index = favorites.firstIndex(of: id) {
            favorites.remove(at: index)
            return true
        }
        guard !id.isEmpty, favorites.count < Self.maxFavorites else { return false }
        favorites.append(id)
        return true
    }

    /// Forgets what ran and the searches. The favorites stay.
    public mutating func forget() { uses = [:] }
}

/// The first rows of the palette without text: the favorites and the last used entries, then `listed`, without the rows that are above.
/// An app that has its windows under it stays there too, or the windows would have no app.
public func paletteHome(_ listed: [PaletteEntry], others: [PaletteEntry], memory: PaletteMemory) -> [(section: String, entry: PaletteEntry)] {
    var byID: [String: PaletteEntry] = [:]
    for entry in listed + others where !entry.id.isEmpty && byID[entry.id] == nil { byID[entry.id] = entry }
    let favorites = memory.favorites.compactMap { byID[$0] }
    let shown = Set(memory.favorites + listed.map(\.id))
    let recent = memory.recent.filter { !shown.contains($0) }.compactMap { byID[$0] }.prefix(PaletteMemory.maxRecent)
    let rest = listed.enumerated().filter { index, entry in
        entry.id.isEmpty || !memory.favorites.contains(entry.id) || (index + 1 < listed.count && listed[index + 1].kind == .windows)
    }.map(\.element)
    return favorites.map { ("Favorites", $0) } + recent.map { ("Recent", $0) } + rest.map { ("Apps & Windows", $0) }
}

/// The found entries with the kinds together: the kind of the best match first. Each kind shows at most `limit` rows, because the filter
/// of the kind shows them all.
public func paletteSections(_ found: [PaletteEntry], limit: Int) -> [PaletteEntry] {
    var kinds: [PaletteMode] = []
    var groups: [PaletteMode: [PaletteEntry]] = [:]
    for entry in found {
        if groups[entry.kind] == nil { kinds.append(entry.kind) }
        groups[entry.kind, default: []].append(entry)
    }
    return kinds.flatMap { groups[$0]!.prefix(limit) }
}
