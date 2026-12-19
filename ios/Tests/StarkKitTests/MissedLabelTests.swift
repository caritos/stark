import Foundation
import Testing
@testable import StarkKit

@Suite("MissedLabel")
struct MissedLabelTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// The row `mergeAppleItems` builds for one repeating reminder.
    private func row(due: Date, dueHasTime: Bool = false, completed: Bool = false, everyDay: Bool = true,
                     today: Date) -> AgendaItem {
        let reminder = AppleFixtures.reminder(
            "r", due: due, dueHasTime: dueHasTime, isCompleted: completed, completedAt: completed ? due : nil,
            isRecurring: true, repeatsEveryDay: everyDay)
        let rows = mergeAppleItems(snapshot: AppleFixtures.snapshot(reminders: [reminder]),
                                   in: date(1, 1)...date(12, 31), today: today, calendar: calendar)
        return rows[0]
    }

    // MARK: text

    @Test("singular, plural and capped from 90")
    func text() {
        #expect(MissedLabel.text(days: 1) == "Missed 1 day")
        #expect(MissedLabel.text(days: 2) == "Missed 2 days")
        #expect(MissedLabel.text(days: 89) == "Missed 89 days")
        #expect(MissedLabel.text(days: 90) == "Missed 90+ days")
        #expect(MissedLabel.text(days: 200) == "Missed 90+ days")
    }

    // MARK: isEveryDay

    @Test("only a plain daily rule is every day")
    func everyDay() {
        #expect(RecurrenceRule(frequency: .daily).isEveryDay)
        #expect(RecurrenceRule(frequency: .daily, count: 5).isEveryDay)
        #expect(!RecurrenceRule(frequency: .daily, interval: 2).isEveryDay)
        #expect(!RecurrenceRule(frequency: .daily, byDay: [.monday]).isEveryDay)
        #expect(!RecurrenceRule(frequency: .daily, byMonthDay: [1]).isEveryDay)
        #expect(!RecurrenceRule(frequency: .daily, byPositionalDay: [PositionalDay(position: .first, dayType: .weekday(.monday))]).isEveryDay)
        #expect(!RecurrenceRule(frequency: .daily, byMonth: [.january]).isEveryDay)
        #expect(!RecurrenceRule(frequency: .weekly,
                                byDay: [.monday, .tuesday, .wednesday, .thursday, .friday]).isEveryDay)
    }

    // MARK: missedDays

    @Test("due yesterday is one missed day")
    func yesterday() {
        let today = date(9, 23, 12)
        #expect(row(due: date(9, 22), today: today).missedDays(today: today, calendar: calendar) == 1)
    }

    @Test("calendar days across both DST changes")
    func daylightSaving() {
        // Spring forward, 2026-03-08: Mar 7 23:30 to Mar 9 00:15 is under 24 h of clock time.
        let spring = date(3, 9, 0, 15)
        #expect(row(due: date(3, 7, 23, 30), dueHasTime: true, today: spring)
            .missedDays(today: spring, calendar: calendar) == 2)
        // Fall back, 2026-11-01.
        let autumn = date(11, 2, 9)
        #expect(row(due: date(10, 31), today: autumn).missedDays(today: autumn, calendar: calendar) == 2)
    }

    @Test("nil for another repeat, a completed one and one due today")
    func notMissed() {
        let today = date(9, 23, 12)
        #expect(row(due: date(9, 22), everyDay: false, today: today)
            .missedDays(today: today, calendar: calendar) == nil)
        #expect(row(due: date(9, 22), completed: true, today: today)
            .missedDays(today: today, calendar: calendar) == nil)
        #expect(row(due: date(9, 23, 8), dueHasTime: true, today: today)
            .missedDays(today: today, calendar: calendar) == nil)
    }

    @Test("a planned or stored-item copy of the row keeps the count")
    func copies() {
        let today = date(9, 23, 12)
        let original = row(due: date(9, 22), today: today)
        let details = ItemDetails(reminder: Reminder(id: "apple-r", title: "Stored", dueDate: date(9, 22),
                                                     recurrence: RecurrenceRule(frequency: .daily)),
                                  calendarID: "list1")
        #expect(original.withStoredItem(details).missedDays(today: today, calendar: calendar) == 1)

        // Planned for tomorrow: applyPlans keeps the row and adds a planned copy.
        let plan = PlanBlock(reminderID: "apple-r", occurrence: date(9, 22), start: date(9, 24, 10),
                             minutes: 30)
        let rows = applyPlans([original], plans: [plan], today: today, calendar: calendar)
        let planned = rows.filter { $0.plan != nil }
        #expect(planned.count == 1)
        #expect(planned.first?.missedDays(today: today, calendar: calendar) == 1)
    }

    // MARK: missedLine

    @Test("date-only reads the label alone, timed puts the time first")
    func line() {
        let today = date(9, 23, 12)
        let time: (Date) -> String = { _ in "T" }
        #expect(row(due: date(9, 22), today: today)
            .missedLine(today: today, calendar: calendar, time: time) == "Missed 1 day")
        #expect(row(due: date(9, 21, 9), dueHasTime: true, today: today)
            .missedLine(today: today, calendar: calendar, time: time) == "T · Missed 2 days")
        #expect(row(due: date(9, 22), everyDay: false, today: today)
            .missedLine(today: today, calendar: calendar, time: time) == nil)
    }

    @Test("a reminder timed at 00:00 keeps its time")
    func timedAtMidnight() {
        let today = date(9, 23, 12)
        #expect(row(due: date(9, 21), dueHasTime: true, today: today)
            .missedLine(today: today, calendar: calendar, time: { _ in "T" }) == "T · Missed 2 days")
    }
}
