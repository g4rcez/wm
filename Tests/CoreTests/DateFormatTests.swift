import Foundation
import Testing

@testable import Core

struct DateFormatTests {
    private let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!
    private let english = Locale(identifier: "en_US")

    /// Monday, 30 November 2026, 14:59:05 in São Paulo.
    private var date: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = saoPaulo
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 14, minute: 59, second: 5))!
    }

    private func render(_ format: String) throws -> String {
        try DateFormat.render(format, date: date, timeZone: saoPaulo, locale: english)
    }

    @Test func theFormatOfCalendrShowsATimeAtAnotherZone() throws {
        #expect(try render("HH:mm | HH:mm@GMT-5 'work'") == "14:59 | 12:59 work")
        #expect(try render("HH:mm@UTC+5:30") == "23:29")
        #expect(try render("HH:mm@America/New_York") == "12:59")
    }

    @Test func theLettersOfUnicodeWorkAsInDateFns() throws {
        #expect(try render("EEE d MMM") == "Mon 30 Nov")
        #expect(try render("h:mm a") == "2:59 PM")
        #expect(try render("yyyy-MM-dd'T'HH:mm:ss") == "2026-11-30T14:59:05")
    }

    @Test func theLettersOfDateFnsAlone() throws {
        #expect(try render("do MMMM yyyy") == "30th November 2026")
        #expect(try render("Qo") == "4th")
        #expect(try render("I R i iiii") == "49 2026 1 Monday")
    }

    @Test func quotedTextIsShownAsItIs() throws {
        #expect(try render("'It''s' HH'h'") == "It's 14h")
    }

    @Test func anUnknownZoneIsAnError() {
        #expect(throws: DateFormat.UnknownZone(name: "Mars/Base")) { try render("HH@Mars/Base") }
    }
}
