import Foundation

/// The label of a missed every-day reminder (issue #129): the number of days missed replaces the
/// old due date. Show only: nothing in Apple changes.
public enum MissedLabel {
    public static func text(days: Int) -> String {
        let cap = AgendaWindow.overdueLookbackDays
        if days >= cap { return "Missed \(cap)+ days" }
        return days == 1 ? "Missed 1 day" : "Missed \(days) days"
    }
}

extension AgendaItem {
    /// Whole calendar days from the due date to `today`, or nil unless the row is an overdue
    /// reminder that repeats every day.
    public func missedDays(today: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Int? {
        guard appleSource.repeatsEveryDay else { return nil }
        return daysOverdue(today: today, calendar: calendar)
    }

    /// "Missed 2 days", after the due time when there is one ("9:00 AM · Missed 2 days"); nil
    /// when `missedDays` is. A midnight occurrence is date-only and has no time.
    public func missedLine(today: Date, calendar: Calendar = Calendar(identifier: .gregorian),
                           time: (Date) -> String) -> String? {
        guard let days = missedDays(today: today, calendar: calendar) else { return nil }
        let label = MissedLabel.text(days: days)
        guard calendar.startOfDay(for: occurrence) != occurrence else { return label }
        return "\(time(occurrence)) · \(label)"
    }
}
