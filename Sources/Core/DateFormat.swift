import Foundation

/// Dates in the format of date-fns (https://date-fns.org/docs/format), with the time zones of Calendr: `HH:mm@GMT-5` (or
/// `@UTC+5:30`, `@America/New_York`) shows the text before the `@`, up to a space, at that zone.
/// date-fns takes the letters of Unicode (those of `DateFormatter`) and adds the ones that this file does itself: a trailing
/// `o` (ordinal: `do` is 1st), `P`/`p` (the date and time of the locale), `t`/`T` (Unix seconds and milliseconds),
/// `R`, `I` and `i` (ISO year, week and day of week). Quoted text (`'at'`) is shown as it is; `''` is a quote.
public enum DateFormat {
    public struct UnknownZone: Error, Equatable {
        public var name: String
    }

    public struct InvalidTime: Error, Equatable {}

    /// The seconds before and after 1970 that date-fns takes for a date.
    static let limit = 8.64e12

    enum Piece: Equatable {
        case text(String)
        case token(Character, count: Int, ordinal: Bool)
        /// `P` and `p`: the date and the time styles of the locale, 0 for none.
        case styles(date: Int, time: Int)
    }

    public static func render(_ format: String, date: Date, timeZone: TimeZone = .current, locale: Locale = .current) throws -> String {
        guard abs(date.timeIntervalSince1970) <= limit else { throw InvalidTime() }
        let zoned = #/(\S+)@(GMT[+-]\d{1,2}(?::\d{2})?|UTC[+-]\d{1,2}(?::\d{2})?|[A-Za-z_]+(?:/[A-Za-z0-9_+\-]+)+|UTC|GMT)/#
        var out = "", rest = format[...]
        while let match = rest.firstMatch(of: zoned) {
            let name = String(match.output.2)
            guard let zone = zone(name) else { throw UnknownZone(name: name) }
            out += text(pieces(String(rest[..<match.range.lowerBound])), date, timeZone, locale)
            out += text(pieces(String(match.output.1)), date, zone, locale)
            rest = rest[match.range.upperBound...]
        }
        return out + text(pieces(String(rest)), date, timeZone, locale)
    }

    /// `GMT-5`, `UTC+5:30`, `UTC` or a name of the time zone database, like `America/New_York`.
    static func zone(_ name: String) -> TimeZone? {
        if name == "UTC" || name == "GMT" { return TimeZone(secondsFromGMT: 0) }
        if let offset = name.wholeMatch(of: #/(?:GMT|UTC)([+-])(\d{1,2})(?::(\d{2}))?/#) {
            guard let hours = Int(offset.output.2), hours <= 14 else { return nil }
            let minutes = offset.output.3.flatMap { Int($0) } ?? 0
            guard minutes < 60 else { return nil }
            return TimeZone(secondsFromGMT: (offset.output.1 == "-" ? -1 : 1) * (hours * 3600 + minutes * 60))
        }
        return TimeZone(identifier: name)
    }

    /// The letters that take an `o` for the ordinal, as in date-fns.
    private static let ordinals: Set<Character> = ["y", "Y", "R", "u", "Q", "q", "M", "L", "w", "I", "d", "D", "i", "e", "c", "h", "H", "K", "k", "m", "s"]

    static func pieces(_ format: String) -> [Piece] {
        let characters = Array(format)
        var pieces: [Piece] = []
        func add(_ text: String) {
            if case .text(let before) = pieces.last { pieces[pieces.count - 1] = .text(before + text) } else { pieces.append(.text(text)) }
        }
        func run(from start: Int) -> Int {
            var end = start
            while end < characters.count, characters[end] == characters[start] { end += 1 }
            return end - start
        }
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "'" {
                if index + 1 < characters.count, characters[index + 1] == "'" {
                    add("'")
                    index += 2
                    continue
                }
                var quoted = "", end = index + 1
                while end < characters.count {
                    if characters[end] == "'" {
                        if end + 1 < characters.count, characters[end + 1] == "'" {
                            quoted.append("'")
                            end += 2
                            continue
                        }
                        break
                    }
                    quoted.append(characters[end])
                    end += 1
                }
                add(quoted)
                index = end + 1
            } else if character.isASCII, character.isLetter {
                let count = run(from: index)
                index += count
                if character == "P" || character == "p" {
                    var time = character == "p" ? count : 0
                    if character == "P", index < characters.count, characters[index] == "p" {
                        time = run(from: index)
                        index += time
                    }
                    pieces.append(.styles(date: character == "P" ? count : 0, time: time))
                } else {
                    let ordinal = ordinals.contains(character) && index < characters.count && characters[index] == "o"
                    if ordinal { index += 1 }
                    pieces.append(.token(character, count: count, ordinal: ordinal))
                }
            } else {
                add(String(character))
                index += 1
            }
        }
        return pieces
    }

    private static func text(_ pieces: [Piece], _ date: Date, _ zone: TimeZone, _ locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = zone
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = zone
        func icu(_ apply: (DateFormatter) -> Void) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = zone
            apply(formatter)
            return formatter.string(from: date)
        }
        func padded(_ number: Int, _ count: Int) -> String {
            let digits = String(abs(number))
            return (number < 0 ? "-" : "") + String(repeating: "0", count: max(0, count - digits.count)) + digits
        }
        let styles: [DateFormatter.Style] = [.none, .short, .medium, .long, .full]
        return pieces.map { piece in
            switch piece {
            case .text(let text): return text
            case .styles(let dateStyle, let timeStyle):
                return icu {
                    $0.dateStyle = styles[min(dateStyle, 4)]
                    $0.timeStyle = styles[min(timeStyle, 4)]
                }
            case .token(let letter, let count, let ordinal):
                if ordinal, let number = number(letter, date, calendar, iso) {
                    let formatter = NumberFormatter()
                    formatter.locale = locale
                    formatter.numberStyle = .ordinal
                    return formatter.string(from: NSNumber(value: number)) ?? String(number)
                }
                switch letter {
                case "t": return String(Int(date.timeIntervalSince1970.rounded(.down)))
                case "T": return String(Int((date.timeIntervalSince1970 * 1000).rounded(.down)))
                case "R":
                    let year = iso.component(.yearForWeekOfYear, from: date)
                    return count == 2 ? padded(year % 100, 2) : padded(year, count)
                case "I": return padded(iso.component(.weekOfYear, from: date), count)
                case "i" where count <= 2: return padded(number("i", date, calendar, iso) ?? 0, count)
                // date-fns iii...iiiiii are the names of the day: Mon, Monday, M, Mo.
                case "i": return icu { $0.dateFormat = String(repeating: "E", count: count) }
                default: return icu { $0.dateFormat = String(repeating: letter, count: count) }
                }
            }
        }.joined()
    }

    private static func number(_ letter: Character, _ date: Date, _ calendar: Calendar, _ iso: Calendar) -> Int? {
        let hour = calendar.component(.hour, from: date)
        let weekday = calendar.component(.weekday, from: date)
        switch letter {
        case "y", "u": return calendar.component(.year, from: date)
        case "Y": return calendar.component(.yearForWeekOfYear, from: date)
        case "R": return iso.component(.yearForWeekOfYear, from: date)
        case "Q", "q": return (calendar.component(.month, from: date) - 1) / 3 + 1
        case "M", "L": return calendar.component(.month, from: date)
        case "w": return calendar.component(.weekOfYear, from: date)
        case "I": return iso.component(.weekOfYear, from: date)
        case "d": return calendar.component(.day, from: date)
        case "D": return calendar.ordinality(of: .day, in: .year, for: date)
        case "i": return (weekday + 5) % 7 + 1
        case "e", "c": return (weekday - calendar.firstWeekday + 7) % 7 + 1
        case "h": return hour % 12 == 0 ? 12 : hour % 12
        case "H": return hour
        case "K": return hour % 12
        case "k": return hour == 0 ? 24 : hour
        case "m": return calendar.component(.minute, from: date)
        case "s": return calendar.component(.second, from: date)
        default: return nil
        }
    }
}
