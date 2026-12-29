import Foundation

/// The text of a replacement: `{{name}}`, `{{form.field}}`, and `$|$` for the place of the cursor.
public enum ExpandTemplate {
    // Not a stored `Regex`: that type is not Sendable.
    private static var variable: Regex<(Substring, Substring, Substring?)> { /\{\{\s*(\w+)(?:\.(\w+))?\s*\}\}/ }

    /// The names of the variables in `text`.
    public static func references(in text: String) -> [String] {
        text.contains("{{") ? text.matches(of: variable).map { String($0.1) } : []
    }

    /// Puts the values in. `\{\{` and `\}\}` are the braces themselves. In a snippet of VS Code only the variables that exist count:
    /// `{{name}}` is code of a template there.
    public static func fill(_ text: String, _ values: [String: ExpandValue], syntax: ExpandSyntax = .named) throws -> String {
        guard text.contains("{{") || text.contains("\\{") else { return text }
        var out = "", last = text.startIndex
        func literal(_ part: Substring) -> String {
            syntax == .vscode ? String(part) : String(part).replacing("\\{\\{", with: "{{").replacing("\\}\\}", with: "}}")
        }
        for found in text.matches(of: variable) where syntax == .named || values[String(found.1)] != nil {
            out += literal(text[last..<found.range.lowerBound])
            out += try value(String(found.1), field: found.2.map(String.init), in: values)
            last = found.range.upperBound
        }
        return out + literal(text[last...])
    }

    private static func value(_ name: String, field: String?, in values: [String: ExpandValue]) throws -> String {
        switch (values[name], field) {
        case (.text(let text)?, nil): return text
        case (.fields(let fields)?, let field?):
            guard let text = fields[field] else { throw ExpandError("the form '\(name)' has no field '\(field)'") }
            return text
        case (.fields?, nil): throw ExpandError("'{{\(name)}}' is a form: name a field, like {{\(name).field}}")
        case (.text?, let field?): throw ExpandError("'\(name)' has no field '\(field)'")
        case (nil, _): throw ExpandError("there is no variable '\(name)'")
        }
    }

    /// Takes the first `$|$` out. `back` is how many characters the cursor goes back from the end.
    public static func cursor(in text: String) -> (text: String, back: Int) {
        guard let hint = text.range(of: "$|$") else { return (text, 0) }
        let after = text[hint.upperBound...]
        return (String(text[..<hint.lowerBound] + after), after.count)
    }

    /// The case of the trigger, for the replacement.
    public static func apply(_ letterCase: ExpandHit.Case, style: ExpandUppercase, to text: String) -> String {
        switch (letterCase, style) {
        case (.asWritten, _): text
        case (.capitalized, _), (.uppercase, .capitalize): text.firstCapitalized
        case (.uppercase, .uppercase): text.uppercased()
        case (.uppercase, .capitalizeWords):
            text.split(separator: " ", omittingEmptySubsequences: false).map { String($0).firstCapitalized }.joined(separator: " ")
        }
    }

    /// A piece of a form: text, or the name of a field (`[[name]]`).
    public enum FormPart: Sendable, Equatable { case text(String), field(String) }

    /// The lines of the layout of a form.
    public static func form(_ layout: String) -> [[FormPart]] {
        layout.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            var parts: [FormPart] = [], last = line.startIndex
            func add(_ text: Substring) {
                if !text.isEmpty { parts.append(.text(String(text).replacing("\\[\\[", with: "[[").replacing("\\]\\]", with: "]]"))) }
            }
            for found in line.matches(of: /\[\[\s*(\w+)\s*\]\]/) {
                add(line[last..<found.range.lowerBound])
                parts.append(.field(String(found.1)))
                last = found.range.upperBound
            }
            add(line[last...])
            return parts
        }
    }

    /// The replacement of a match that is a form: `[[name]]` → `{{form.name}}`.
    public static func replacement(ofForm layout: String, variable: String) -> String {
        layout.replacing(/\[\[\s*(\w+)\s*\]\]/) { "{{\(variable).\($0.1)}}" }
            .replacing("\\[\\[", with: "[[").replacing("\\]\\]", with: "]]")
    }
}

/// A date in the format of `strftime`, which is that of Espanso.
public enum ExpandDate {
    public static func text(_ format: String, date: Date, locale: String? = nil, zone: String? = nil) throws -> String {
        let timeZone: TimeZone
        if let zone {
            guard let named = TimeZone(identifier: zone) else { throw ExpandError("there is no time zone '\(zone)'") }
            timeZone = named
        } else {
            timeZone = .current
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond, .weekday], from: date)
        let offset = timeZone.secondsFromGMT(for: date)
        var time = tm()
        time.tm_year = Int32(parts.year! - 1900)
        time.tm_mon = Int32(parts.month! - 1)
        time.tm_mday = Int32(parts.day!)
        time.tm_hour = Int32(parts.hour!)
        time.tm_min = Int32(parts.minute!)
        time.tm_sec = Int32(parts.second!)
        time.tm_wday = Int32(parts.weekday! - 1)
        time.tm_yday = Int32(calendar.ordinality(of: .day, in: .year, for: date)! - 1)
        time.tm_isdst = timeZone.isDaylightSavingTime(for: date) ? 1 : 0
        time.tm_gmtoff = offset

        // What `strftime` of macOS does not know, and `%s` and `%z`, which it reads in the time zone of the Mac.
        let minutes = abs(offset) / 60
        let sign = offset < 0 ? "-" : "+"
        let own: [Substring: String] = [
            "%P": parts.hour! < 12 ? "am" : "pm", "%s": String(Int(date.timeIntervalSince1970.rounded(.down))),
            "%f": String(format: "%09d", parts.nanosecond!), "%3f": String(format: "%03d", parts.nanosecond! / 1_000_000),
            "%z": String(format: "%@%02d%02d", sign, minutes / 60, minutes % 60),
            "%:z": String(format: "%@%02d:%02d", sign, minutes / 60, minutes % 60),
        ]
        let known = format.replacing(/%(?:%|P|s|f|3f|z|:z)/) { own[$0.output] ?? String($0.output) }
        guard !known.isEmpty else { return "" }

        let name = (locale ?? Locale.current.identifier(.icu)).replacing("-", with: "_").prefix { $0 != "@" }
        let names = newlocale(1 << 6 - 1, "\(name).UTF-8", nil)
        // The locale of this thread only: `strftime_l` is not visible from Swift.
        let previous = names.map { uselocale($0) }
        defer {
            if let previous { uselocale(previous) }
            if let names { freelocale(names) }
        }
        return (timeZone.abbreviation(for: date) ?? "").withCString { abbreviation in
            time.tm_zone = UnsafeMutablePointer(mutating: abbreviation)
            // An answer of 0 means "too small" or "empty": the sentinel tells them apart.
            for size in [256, 4096, 65_536] {
                var bytes = [CChar](repeating: 0, count: size)
                if strftime(&bytes, size, known + "\u{1}", &time) > 0 {
                    return String(decoding: bytes.prefix { $0 != 1 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
                }
            }
            return ""
        }
    }
}
