/// Finds two quick taps of one modifier (`alt-alt`) in the changes of the modifiers.
///
/// It fires when the second tap comes up, so that Shift, then Shift held for a capital letter, is not a double tap.
public struct DoubleTap: Sendable {
    private var held: Modifiers = []
    private var down: (modifier: Modifiers, time: Double, isSecond: Bool)?
    private var first: (modifier: Modifiers, time: Double)?

    public init() {}

    /// Every time the modifiers change, with the ones that are down now. Returns the modifier that was tapped twice. Each tap, and the time
    /// between the starts of the two, is at most `interval` seconds.
    public mutating func flagsChanged(_ now: Modifiers, time: Double, interval: Double) -> Modifiers? {
        guard now != held else { return nil }
        let before = held
        held = now
        if before.isEmpty, now.rawValue.nonzeroBitCount == 1 {
            down = (now, time, first.map { $0.modifier == now && time - $0.time <= interval } ?? false)
            return nil
        }
        guard now.isEmpty, let tap = down, time - tap.time <= interval else {
            cancel()
            return nil
        }
        cancel()
        if tap.isSecond { return tap.modifier }
        first = (tap.modifier, tap.time)
        return nil
    }

    /// A key, a click or a scroll: the modifier was held for it, not tapped.
    public mutating func cancel() {
        down = nil
        first = nil
    }
}
