// ios/Sources/StarkKit/Planner/MonthGrid.swift
import Foundation

/// One cell of the month grid: a real calendar date, flagged with whether it belongs to the month
/// being shown (the others are the neighbouring months' leading/trailing days).
public struct GridDay: Hashable, Sendable, Identifiable {
    public let year: Int
    public let month0: Int
    public let day: Int
    public let isInMonth: Bool
    /// `yyyy-MM-dd`. Computed once at init (the view reads it several times per cell per render).
    public let iso: String

    public init(year: Int, month0: Int, day: Int, isInMonth: Bool) {
        self.year = year
        self.month0 = month0
        self.day = day
        self.isInMonth = isInMonth
        self.iso = DateMath.isoDate(year: year, month0: month0, day: day)
    }

    public var id: String { iso }
    /// Local noon of this day (`DateMath.date(from:)`), the app's usual "a day" timestamp.
    public var date: Date { DateMath.date(from: iso) }
}

/// Weeks run Monday to Sunday (ISO-8601) everywhere a week is shown.
public enum WeekStart {
    /// The column of `date` in a Monday-first week: 0 = Monday ... 6 = Sunday.
    public static func column(of date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// Start of the Monday on or before `date`.
    public static func monday(onOrBefore date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
        let day = calendar.startOfDay(for: date)
        let monday = calendar.date(byAdding: .day, value: -column(of: day, calendar: calendar), to: day) ?? day
        return calendar.startOfDay(for: monday)
    }
}

/// The cells of a Monday-first month grid. Always 6 rows x 7 columns = 42 cells, so the grid (and
/// the agenda below it) never resizes as the user pages between months.
public enum MonthGrid {
    public static let dayCount = 42

    public static func days(for month: YearMonth) -> [GridDay] {
        let firstOfMonth = DateMath.isoDate(year: month.year, month0: month.month0, day: 1)
        // The column of day 1, i.e. how many cells precede it.
        let leading = WeekStart.column(of: DateMath.date(from: firstOfMonth))
        return (0..<dayCount).map { index in
            let c = DateMath.components(DateMath.addDays(firstOfMonth, index - leading))
            return GridDay(
                year: c.year,
                month0: c.month0,
                day: c.day,
                isInMonth: c.year == month.year && c.month0 == month.month0
            )
        }
    }

    /// The seven cells of the Monday-first week containing `date`. `isInMonth` is relative to
    /// `date`'s own month, so the days of a neighbouring month in the same row are flagged.
    public static func weekRow(containing date: Date) -> [GridDay] {
        let iso = DateMath.isoDate(from: date)
        let c = DateMath.components(iso)
        let weekday = WeekStart.column(of: date)
        return (0..<7).map { index in
            let day = DateMath.components(DateMath.addDays(iso, index - weekday))
            return GridDay(
                year: day.year,
                month0: day.month0,
                day: day.day,
                isInMonth: day.year == c.year && day.month0 == c.month0
            )
        }
    }

    /// The ISO-8601 week number of a Monday-first row.
    public static func weekNumber(of row: [GridDay]) -> Int {
        Calendar(identifier: .iso8601).component(.weekOfYear, from: row[0].date)
    }

    /// The day `weeks` whole weeks from `date` (negative goes back), as local noon.
    public static func weekStepped(_ date: Date, by weeks: Int) -> Date {
        DateMath.date(from: DateMath.addDays(DateMath.isoDate(from: date), weeks * 7))
    }

    /// Everything the grid shows: from the start of the first cell's day to the last second of the
    /// last cell's day. Stepped with `calendar`, never by 86 400 seconds, so DST days are right.
    ///
    /// The cell dates come from `DateMath`, which is hard-wired to `TimeZone.current`, and
    /// `mergeAppleItems` (by default) also uses the current time zone, so `calendar` must share
    /// the current time zone (the default does); a calendar in a different zone would shift the
    /// range by a day.
    public static func range(
        for month: YearMonth,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> ClosedRange<Date> {
        let cells = days(for: month)
        let first = calendar.startOfDay(for: cells[0].date)
        let lastStart = calendar.startOfDay(for: cells[cells.count - 1].date)
        let dayAfterLast = calendar.date(byAdding: .day, value: 1, to: lastStart) ?? lastStart.addingTimeInterval(86_400)
        return first...dayAfterLast.addingTimeInterval(-1)
    }
}
