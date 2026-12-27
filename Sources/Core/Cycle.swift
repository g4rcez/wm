/// The item `step` places after `current`, around the ends. The first item when `current` is not in the list, `nil` when the
/// list is empty.
public func nextInCycle<Item: Equatable>(after current: Item?, in items: [Item], step: Int = 1) -> Item? {
    guard let current, let index = items.firstIndex(of: current) else { return items.first }
    let count = items.count
    return items[((index + step) % count + count) % count]
}
