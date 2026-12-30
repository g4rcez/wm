/// What the next key of a waiting sequence does.
public enum SequenceStep: Equatable, Sendable {
    /// These steps are bound.
    case run([Chord])
    /// These steps start a longer sequence.
    case wait([Chord])
    /// The key does nothing, and the sequence goes on.
    case ignore
    case end

    /// `staysOpen`: a persistent layer without a timeout, which only Escape or its first chord closes. `isBound` and `isStart` say whether
    /// the steps are a bind, or the start of one.
    public static func next(
        after pending: [Chord], chord: Chord, staysOpen: Bool, isBound: ([Chord]) -> Bool, isStart: ([Chord]) -> Bool
    ) -> SequenceStep {
        if chord.key == "esc", chord.modifiers.subtracting(.hyper).isEmpty { return .end }
        // The hyper key may still be down for the next step: `hyper-w>1` takes `hyper-1` as well as `1`.
        var candidates = [chord]
        if chord.modifiers.contains(.hyper) { candidates.append(Chord(modifiers: chord.modifiers.subtracting(.hyper), key: chord.key)) }
        for candidate in candidates {
            let steps = pending + [candidate]
            if isBound(steps) { return .run(steps) }
            if isStart(steps) { return .wait(steps) }
            // Before the chord without hyper: in the layer `hyper-w`, `hyper-w` closes it, also when `hyper-w>w` is a bind.
            if staysOpen, candidate == pending.first { return .end }
        }
        return staysOpen ? .ignore : .end
    }
}
