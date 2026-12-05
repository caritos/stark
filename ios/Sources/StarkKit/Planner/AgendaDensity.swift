// ios/Sources/StarkKit/Planner/AgendaDensity.swift
import Foundation

/// How many task and event rows fall on one calendar day. Raw counts: the month grid decides how
/// many markers to draw (it caps them), this never does.
public struct DayDensity: Equatable, Sendable {
    public var tasks: Int
    public var events: Int
    /// Distinct `0xRRGGBB` calendar colours of the day's event rows, first-seen order, at most
    /// `maxEventColors`. Empty when there are no events or none carries a colour.
    public var eventColors: [UInt32]

    public static let maxEventColors = 5

    public init(tasks: Int, events: Int, eventColors: [UInt32] = []) {
        self.tasks = tasks
        self.events = events
        self.eventColors = eventColors
    }

    mutating func addEventColor(_ rgb: UInt32?) {
        guard let rgb, eventColors.count < Self.maxEventColors, !eventColors.contains(rgb) else { return }
        eventColors.append(rgb)
    }

    /// A day with nothing on it. The density functions never store these; the view falls back to it.
    public static let none = DayDensity(tasks: 0, events: 0)

    /// The tint strength for the year view: the total count bucketed 0, 1, 2-3, 4 or more.
    public var level: Int {
        switch tasks + events {
        case 0: return 0
        case 1: return 1
        case 2...3: return 2
        default: return 3
        }
    }

    /// What VoiceOver reads for a month-grid day cell: the day number, "today" when it is, then
    /// the task and event counts (omitted when zero), e.g. "20, today, 3 tasks, 1 event".
    public func accessibilityLabel(day: Int, isToday: Bool) -> String {
        accessibilityLabel(title: "\(day)", isToday: isToday)
    }

    /// The same label with `title` (for example "Oct 1" for a neighbouring-month cell) in place
    /// of the bare day number, e.g. "Oct 1, today, 3 tasks, 1 event".
    public func accessibilityLabel(title: String, isToday: Bool) -> String {
        var parts = [title]
        if isToday { parts.append("today") }
        if tasks > 0 { parts.append("\(tasks) \(tasks == 1 ? "task" : "tasks")") }
        if events > 0 { parts.append("\(events) \(events == 1 ? "event" : "events")") }
        return parts.joined(separator: ", ")
    }
}

/// Per-day task/event counts for every cell of `month`'s grid — the month itself plus the
/// neighbouring months' leading/trailing days — keyed by ISO date (`yyyy-MM-dd`), only days with
/// something on them. Raw counts, for the month grid's markers.
///
/// Counts the agenda's own rows (`agendaWithApple` over the whole grid range), so the grid can
/// never disagree with the agenda about what is on a day. A reminder row (open, completed, or
/// overdue-pinned) counts as a task and an event row as an event. An overdue reminder therefore
/// counts on **today's** cell (its `displayDate`), not its due date, and only when today falls
/// inside the grid range; completed reminders count on their due date. `plans` are applied as in
/// the agenda (`applyPlans`): a task planned for another day counts on both days.
///
/// The grid's cell dates come from `DateMath`, which is hard-wired to `TimeZone.current`, so the
/// injected `calendar` must share the current time zone (the default does); a calendar in a
/// different zone would shift the range by a day. Days are keyed and stepped with the calendar,
/// never by 86 400 seconds, so 23- and 25-hour DST days key correctly.
public func gridDensity(
    month: YearMonth,
    today: Date = Date(),
    calendar: Calendar = Calendar(identifier: .gregorian),
    plans: [PlanBlock] = [],
    apple: AppleSnapshot
) -> [String: DayDensity] {
    densityCounts(range: MonthGrid.range(for: month, calendar: calendar), today: today, calendar: calendar, plans: plans, apple: apple)
}

/// The counting rule shared by the grid and the year: per-day task/event counts for every agenda
/// row inside `range`, keyed by ISO date, only days with something.
private func densityCounts(
    range: ClosedRange<Date>,
    today: Date,
    calendar: Calendar,
    plans: [PlanBlock],
    apple: AppleSnapshot
) -> [String: DayDensity] {
    var result: [String: DayDensity] = [:]
    // The agenda's own order (`agendaWithApple`): Apple rows merged first, then plans, with the
    // snapshot, so a reminder planned onto a day counts there even when due outside `range`.
    let items = agendaWithApple(local: [], snapshot: apple, plans: plans, range: range, today: today,
                                calendar: calendar)
    for item in items {
        // Overdue rows are pinned to today even when today is outside the range; they belong to a
        // cell that is not in this range.
        guard range.contains(item.displayDate) else { continue }
        let c = calendar.dateComponents([.year, .month, .day], from: item.displayDate)
        guard let year = c.year, let monthNumber = c.month, let day = c.day else { continue }
        let iso = DateMath.isoDate(year: year, month0: monthNumber - 1, day: day)
        switch item.kind {
        case .event:
            result[iso, default: .none].events += 1
            result[iso, default: .none].addEventColor(item.appleSource?.colorRGB)
        case .reminder: result[iso, default: .none].tasks += 1
        }
    }
    return result
}

/// Everything the year view shows: from the start of Jan 1 to the last second of Dec 31, stepped
/// with `calendar` (never by 86 400 seconds), so DST days are right. Like `MonthGrid.range`, the
/// injected `calendar` must share the current time zone.
public enum YearGrid {
    public static func range(year: Int, calendar: Calendar = Calendar(identifier: .gregorian)) -> ClosedRange<Date> {
        let first = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let start = calendar.startOfDay(for: first)
        let nextYear = calendar.date(byAdding: .year, value: 1, to: start) ?? start.addingTimeInterval(365 * 86_400)
        return start...nextYear.addingTimeInterval(-1)
    }
}

/// Per-day task/event counts for a whole calendar year, keyed by ISO date (`yyyy-MM-dd`), only
/// days of that year with something on them. Same rules as `gridDensity` (an overdue reminder
/// counts on today's day, and only when today is inside the year), with the same time-zone
/// contract.
public func yearDensity(
    year: Int,
    today: Date = Date(),
    calendar: Calendar = Calendar(identifier: .gregorian),
    plans: [PlanBlock] = [],
    apple: AppleSnapshot
) -> [String: DayDensity] {
    densityCounts(range: YearGrid.range(year: year, calendar: calendar), today: today, calendar: calendar, plans: plans, apple: apple)
}
