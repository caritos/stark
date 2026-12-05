// ios/Sources/StarkKit/Planner/AgendaWindow.swift
import Foundation

/// The single source of truth for the agenda's windows.
///
/// - `range(around:)` is the **display** window (today - 14 days through today + 60 days):
///   what `AgendaView` shows.
/// - `loadRange(around:)` is the wider window reaching back `overdueLookbackDays`: what the
///   planner's Apple fetch window is built from (`PlannerDays.loadRange`) and `DayPlanModel`'s
///   merge range. It does not limit which open reminders show as overdue (any age does).
///
/// Both windows are **whole days**: the lower bound is the very start of the first day and the
/// upper bound the last second of the last day. (They used to be local noon timestamps, which
/// made the agenda's `range.contains` silently drop events before noon on the first day and
/// after noon on the last day.)
///
/// The display range is always a subset of the load range.
///
/// Days are stepped with the calendar, never by adding 86 400 seconds, so a 23- or 25-hour DST
/// day still lands on the right midnight. `calendar` is injectable for tests.
public enum AgendaWindow {
    public static let daysBefore = 14
    public static let daysAfter = 60
    /// How far back `loadRange` and the reminder fetch (`AppleOverlayModel.reload`) reach, and
    /// where the row's "days overdue" label is capped.
    public static let overdueLookbackDays = 90

    /// The display window.
    public static func range(around date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> ClosedRange<Date> {
        wholeDays(from: -daysBefore, through: daysAfter, around: date, calendar: calendar)
    }

    /// `overdueLookbackDays` back through `daysAfter` forward. A superset of `range(around:)`.
    public static func loadRange(around date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> ClosedRange<Date> {
        wholeDays(from: -overdueLookbackDays, through: daysAfter, around: date, calendar: calendar)
    }

    /// Where the agenda's anchor should be after the calendar may have moved on (app foregrounded,
    /// midnight passed, or the clock/timezone changed). `lastSeenToday` is the "today" the UI last
    /// acted on; `current` is the anchor the display window is centred on.
    ///
    /// - Same calendar day as `lastSeenToday`: nothing happened; `current` is returned unchanged.
    /// - A new day, and the anchor was following today (its day is `lastSeenToday`'s day): the
    ///   anchor follows to `now`.
    /// - A new day, but the user had deliberately re-centred elsewhere: `current` is left alone.
    ///
    /// Days are compared with `calendar` (never 24-hour arithmetic), so DST days and timezone
    /// changes decide by the local calendar date.
    public static func refreshedAnchor(
        current: Date,
        lastSeenToday: Date,
        now: Date,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> Date {
        guard !calendar.isDate(now, inSameDayAs: lastSeenToday) else { return current }
        guard calendar.isDate(current, inSameDayAs: lastSeenToday) else { return current }
        return now
    }

    /// Start of the day `first` days from `date`'s day, through the last second of the day
    /// `last` days from it.
    private static func wholeDays(from first: Int, through last: Int, around date: Date, calendar: Calendar) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: date)
        let firstDay = calendar.startOfDay(for: calendar.date(byAdding: .day, value: first, to: today)!)
        let dayAfterLast = calendar.startOfDay(for: calendar.date(byAdding: .day, value: last + 1, to: today)!)
        return firstDay...dayAfterLast.addingTimeInterval(-1)
    }
}
