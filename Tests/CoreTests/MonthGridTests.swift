import Foundation
import Testing

@testable import Core

struct MonthGridTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func text(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
    }

    @Test func aMonthThatStartsOnTheFirstWeekdayStartsWithItsFirstDay() {
        let calendar = calendar(firstWeekday: 1)
        let november = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30))!
        let days = MonthGrid.days(of: november, calendar: calendar)

        #expect(days.count == 42)
        #expect(text(days.first!, calendar) == "2026-11-1")
        #expect(text(days.last!, calendar) == "2026-12-12")
    }

    @Test func weeksThatStartOnMondayShowTheEndOfTheMonthBefore() {
        let calendar = calendar(firstWeekday: 2)
        let november = calendar.date(from: DateComponents(year: 2026, month: 11, day: 15))!
        let days = MonthGrid.days(of: november, calendar: calendar)

        #expect(text(days.first!, calendar) == "2026-10-26")
        #expect(text(days[6], calendar) == "2026-11-1")
    }

    @Test func theHolidayCalendarsAreKnownByTheirName() {
        #expect(MonthGrid.isHoliday(calendarTitle: "Feriados no Brasil"))
        #expect(MonthGrid.isHoliday(calendarTitle: "Holidays in United States"))
        #expect(!MonthGrid.isHoliday(calendarTitle: "Work"))
    }
}
