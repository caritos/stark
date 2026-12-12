import Foundation

/// "Remove This Occurrence" for a repeating reminder (#129). EventKit has no skip: a reminder holds
/// one open occurrence, so removing it means moving the due date to the series' next date.
public enum ReminderSkip {
    /// The due date to move to: the series' first date after the current due date and not before
    /// today, at the due date's time of day. Nil means the occurrence can't be removed: the
    /// reminder is completed, read-only or not repeating, its repeat can't be represented, repeats
    /// every day (one check covers it) or ends after a count, nothing is left before its end date,
    /// or it is a monthly or yearly repeat on day 29-31 (moving the date would change the day), or
    /// skips weeks across several weekdays including Sunday.
    /// An occurrence whose time of day does not exist (the spring-forward gap) is passed over.
    public static func nextDue(details: ItemDetails, today: Date, calendar: Calendar) -> Date? {
        guard details.isWritable, !details.hasUnrepresentableRepeat,
              let reminder = details.reminder, !reminder.isCompleted,
              let due = reminder.dueDate,
              var rule = reminder.recurrence, !rule.isEveryDay, rule.count == nil else { return nil }

        // The expander counts weeks from Sunday, EventKit likely from Monday. They only disagree
        // about which week a Sunday is in, so across skipped weeks the date could be off the series.
        let byDay = rule.byDay ?? []
        if rule.frequency == .weekly, rule.interval >= 2, byDay.count > 1, byDay.contains(.sunday) { return nil }

        // Rules are Gregorian, as the expander reads them; only the caller's time zone is used.
        let zone = calendar.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone

        // The expander counts whole months and years elapsed since its anchor. Anchoring on the
        // first day of the due date's month or year makes that count calendar ones, so the day (and
        // month) the anchor used to supply has to be written into the rule.
        var anchor = due
        if rule.frequency == .monthly || rule.frequency == .yearly {
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
            if (rule.byPositionalDay ?? []).isEmpty {
                let days = rule.byMonthDay.flatMap { $0.isEmpty ? nil : $0 } ?? [parts.day!]
                guard days.allSatisfy({ $0 <= 28 }) else { return nil }
                rule.byMonthDay = days
            }
            if rule.frequency == .yearly, (rule.byMonth ?? []).isEmpty {
                guard let month = Month(rawValue: parts.month!) else { return nil }
                rule.byMonth = [month]
            }
            var first = parts
            first.day = 1
            if rule.frequency == .yearly { first.month = 1 }
            guard let start = calendar.date(from: first) else { return nil }
            anchor = start
        }

        // One interval past the earliest candidate holds the next date; a second one covers it
        // falling in the spring-forward gap.
        let unit: Calendar.Component = switch rule.frequency {
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        case .yearly: .year
        }
        let from = max(due, calendar.startOfDay(for: today))
        guard let to = calendar.date(byAdding: unit, value: 2 * rule.interval + 1, to: from) else { return nil }
        let time = calendar.dateComponents([.hour, .minute, .second], from: due)
        return OccurrenceExpander.occurrences(anchor: anchor, rule: rule, exceptionDates: [],
                                              in: from...to, timeZone: calendar.timeZone)
            .lazy
            // A day-by-day walk drifts after a daylight-saving gap: put the due's own time back.
            .compactMap { day -> Date? in
                guard let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                                               second: time.second ?? 0, of: day),
                      calendar.component(.hour, from: date) == time.hour,
                      calendar.component(.minute, from: date) == time.minute else { return nil }
                return date
            }
            .first { $0 > due }
    }
}
