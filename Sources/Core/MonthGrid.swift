import Foundation

/// The days of a month view: 6 whole weeks from the week of the 1st, so the view keeps its height from month to month.
public enum MonthGrid {
    public static func days(of month: Date, calendar: Calendar) -> [Date] {
        let first = calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: first) }
    }

    /// The holidays calendar that macOS subscribes to has the name of the holidays in the language of the system.
    public static func isHoliday(calendarTitle: String) -> Bool {
        let title = calendarTitle.lowercased()
        return ["holiday", "feriado", "festivo", "feiertag", "férié", "festività"].contains { title.contains($0) }
    }
}
