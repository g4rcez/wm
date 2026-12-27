import Foundation

/// The result of a sum such as `2*(3+4)` that is typed in the palette. `nil` when the text is not one: a plain number is not.
/// `*` and `/` can also be `×` and `÷`, `^` is a power and `%` after a number is a hundredth of it.
/// `decimalComma`: the user writes `1,5`; without it a comma makes the text no sum, as it could separate thousands.
public func calculate(_ text: String, decimalComma: Bool) -> String? {
    var parser = SumParser(Array(text.filter { !$0.isWhitespace }), decimalComma: decimalComma)
    guard let value = parser.sum(), parser.isAtEnd, parser.operations > 0, value.isFinite else { return nil }
    let number = value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(format: "%.12g", value)
    return parser.sawComma ? number.replacingOccurrences(of: ".", with: ",") : number
}

private struct SumParser {
    private let characters: [Character]
    private let decimalComma: Bool
    private var position = 0
    private var depth = 0
    var operations = 0
    var sawComma = false
    var isAtEnd: Bool { position == characters.count }

    init(_ characters: [Character], decimalComma: Bool) {
        self.characters = characters
        self.decimalComma = decimalComma
    }

    private mutating func take(_ wanted: String) -> Character? {
        guard position < characters.count, wanted.contains(characters[position]) else { return nil }
        position += 1
        return characters[position - 1]
    }

    mutating func sum() -> Double? {
        guard var value = product() else { return nil }
        while let sign = take("+-−") {
            guard let next = product() else { return nil }
            operations += 1
            value = sign == "+" ? value + next : value - next
        }
        return value
    }

    private mutating func product() -> Double? {
        guard var value = signed() else { return nil }
        while let sign = take("*×/÷") {
            guard let next = signed() else { return nil }
            operations += 1
            value = "*×".contains(sign) ? value * next : value / next
        }
        return value
    }

    /// The sign is weaker than a power: `-2^2` is -4. The depth ends a text that is only signs or brackets.
    private mutating func signed() -> Double? {
        depth += 1
        defer { depth -= 1 }
        guard depth < 100 else { return nil }
        if take("-−") != nil { return signed().map { -$0 } }
        guard let base = atom() else { return nil }
        guard take("^") != nil else { return base }
        operations += 1
        return signed().map { pow(base, $0) }
    }

    private mutating func atom() -> Double? {
        var value: Double
        if take("(") != nil {
            guard let inner = sum(), take(")") != nil else { return nil }
            value = inner
        } else {
            var digits = ""
            while let next = take(decimalComma ? "0123456789.," : "0123456789.") {
                if next == "," { sawComma = true }
                digits.append(next == "," ? "." : next)
            }
            guard let number = Double(digits) else { return nil }
            value = number
        }
        while take("%") != nil {
            operations += 1
            value /= 100
        }
        return value
    }
}
