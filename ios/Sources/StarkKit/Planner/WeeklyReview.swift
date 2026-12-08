// ios/Sources/StarkKit/Planner/WeeklyReview.swift
import Foundation

/// A Monday-to-Sunday look back (or ahead) at what got done and what is still open, from Apple
/// reminders.
///
/// An open reminder is bucketed by its real due date, however old: one missed on Tuesday is still
/// open for *Tuesday's* week. Known limitation: Apple keeps one current occurrence of a repeating
/// reminder, so an unticked series is open only in that occurrence's week, not the later ones.
public struct WeeklyReview: Equatable {
    /// Start of the week's Monday.
    public let weekStart: Date
    /// Start of Monday through the last second of Sunday.
    public let range: ClosedRange<Date>
    /// Reminders completed in the week; `occurrence` is the completion date.
    public let completed: [AgendaItem]
    /// Open reminders whose due date is in the week, by `occurrence` (that due date).
    /// Events add nothing (phase 3, spec decision 3: the attended count was always 0 for Apple
    /// events, whose marks live in the sidecar).
    public let open: [AgendaItem]

    /// e.g. "14 done · 3 open".
    public var countsLabel: String { "\(completed.count) done · \(open.count) open" }

    /// The review as plain text, for pasting into a note or another tool (issue #111): ISO dates so
    /// it parses cleanly, the same counts as the screen, then the completed and still-open lists
    /// (titles only, by occurrence date).
    public func shareText(calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        func day(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return DateMath.isoDate(year: c.year!, month0: c.month! - 1, day: c.day!)
        }
        func lines(_ items: [AgendaItem]) -> String {
            items.isEmpty ? "- (none)" : items.map { "- \(day($0.occurrence)) \($0.title)" }.joined(separator: "\n")
        }
        return """
        Weekly Review: \(day(weekStart)) to \(day(range.upperBound))
        \(countsLabel)

        Completed
        \(lines(completed))

        Still open
        \(lines(open))
        """
    }

    /// The week to open on: last week on a Monday (reviewing the week just ended), otherwise the
    /// current one. Returned as the start of that week's Monday.
    public static func defaultWeekStart(today: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
        let day = calendar.startOfDay(for: today)
        let monday = WeekStart.monday(onOrBefore: day, calendar: calendar)
        let start = monday == day ? calendar.date(byAdding: .day, value: -7, to: monday)! : monday
        return calendar.startOfDay(for: start)
    }

    public static func weekStart(after weekStart: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7, to: weekStart)!)
    }

    public static func weekStart(before weekStart: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: -7, to: weekStart)!)
    }

    /// The start of `weekStart`'s day through the last second of the Saturday six days later.
    /// Stepped with the calendar so a 23- or 25-hour DST day still lands on the right midnight.
    public static func range(forWeekStarting weekStart: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> ClosedRange<Date> {
        let first = calendar.startOfDay(for: weekStart)
        let dayAfterLast = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7, to: first)!)
        return first...dayAfterLast.addingTimeInterval(-1)
    }

    /// Whether the fetched events range covers the week, so its counts mean something.
    public static func isLoaded(weekStarting weekStart: Date, fetched: ClosedRange<Date>?,
                                calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        guard let fetched else { return false }
        let week = range(forWeekStarting: weekStart, calendar: calendar)
        return fetched.lowerBound <= week.lowerBound && fetched.upperBound >= week.upperBound
    }

    /// Read only from what Apple keeps (write-through spec Decision 1, spike (a)):
    /// - a completed reminder counts in the week of its COMPLETION date (`completedAt`, or its due
    ///   date when Apple gave none), and that is its row's `occurrence`. Apple leaves a completed
    ///   copy per completion of a repeating reminder, so those count like one-offs;
    /// - an open dated reminder is open when its current due date is in the week, and is overdue
    ///   when that day is before `today`;
    /// - nothing is derived from a series having moved on (no invented completions), undated
    ///   reminders are in no week, and events add nothing.
    public static func summary(
        weekStarting weekStart: Date,
        apple: AppleSnapshot,
        today: Date = Date(),
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> WeeklyReview {
        let start = calendar.startOfDay(for: weekStart)
        let week = range(forWeekStarting: start, calendar: calendar)

        var completed: [AgendaItem] = []
        var open: [AgendaItem] = []
        for a in apple.reminders {
            let (reminder, source) = appleReminderValue(a, calendar: calendar)
            let date = a.isCompleted ? (a.completedAt ?? reminder.dueDate) : reminder.dueDate
            guard let date, week.contains(date) else { continue }
            let row = AgendaItem(kind: .reminder(reminder), occurrence: date, displayDate: date,
                                 isOverdue: !a.isCompleted && calendar.startOfDay(for: date) < calendar.startOfDay(for: today),
                                 appleSource: source)
            if a.isCompleted { completed.append(row) } else { open.append(row) }
        }
        let byOccurrence: (AgendaItem, AgendaItem) -> Bool = {
            $0.occurrence != $1.occurrence ? $0.occurrence < $1.occurrence : $0.id < $1.id
        }
        return WeeklyReview(
            weekStart: start,
            range: week,
            completed: completed.sorted(by: byOccurrence),
            open: open.sorted(by: byOccurrence)
        )
    }
}
