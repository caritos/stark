// ios/Tests/StarkKitTests/AgendaBuilderTests.swift
import Testing
import Foundation
@testable import StarkKit

/// The agenda rows `mergeAppleItems` builds from an Apple snapshot (`AgendaItem` and its sort live in
/// `AgendaBuilder.swift`).
@Suite("AgendaBuilder")
struct AgendaBuilderTests {
    private let cal = Calendar(identifier: .gregorian)

    /// Fixed "now": Sunday 2026-09-20, 10:00 local. Never `Date()`, so tests are stable.
    private var today: Date { dt("2026-09-20", hour: 10, minute: 0) }
    private var todayStart: Date { cal.startOfDay(for: today) }
    private var display: ClosedRange<Date> { AgendaWindow.range(around: today) }

    /// Noon on the given ISO day.
    private func d(_ iso: String) -> Date { DateMath.date(from: iso) }

    private func dt(_ iso: String, hour: Int, minute: Int) -> Date {
        let c = DateMath.components(iso)
        return cal.date(from: DateComponents(year: c.year, month: c.month0 + 1, day: c.day, hour: hour, minute: minute))!
    }

    private func build(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = []) -> [AgendaItem] {
        mergeAppleItems([], snapshot: AppleFixtures.snapshot(events: events, reminders: reminders), in: display, today: today)
    }

    private func event(_ id: String, _ title: String, start: Date, end: Date? = nil, isAllDay: Bool = false) -> AppleCalendarEvent {
        AppleFixtures.event(id, title: title, start: start, end: end, isAllDay: isAllDay)
    }

    private func reminder(_ id: String, _ title: String, due: Date? = nil, done: Bool = false,
                          priority: Int? = nil) -> AppleReminder {
        AppleFixtures.reminder(id, title: title, due: due, isCompleted: done, completedAt: done ? due : nil,
                               priority: priority)
    }

    private func iso(_ date: Date) -> String { DateMath.isoDate(from: date) }

    // MARK: - Multi-day events

    @Test("a multi-day all-day event has a row on every day it spans, inclusive of the last")
    func multiDayAllDay() {
        let trip = event("t", "Trip", start: cal.startOfDay(for: d("2026-09-25")),
                         end: cal.startOfDay(for: d("2026-09-27")), isAllDay: true)

        let items = build(events: [trip])

        #expect(items.map { iso($0.displayDate) } == ["2026-09-25", "2026-09-26", "2026-09-27"])
        #expect(Set(items.map(\.id)).count == 3)
    }

    @Test("a timed event ending on a later day spans too, keeping its time of day")
    func multiDayTimed() {
        let e = event("t", "Camp", start: dt("2026-09-25", hour: 9, minute: 0),
                      end: dt("2026-09-26", hour: 17, minute: 0))

        let items = build(events: [e])

        #expect(items.map { iso($0.displayDate) } == ["2026-09-25", "2026-09-26"])
        #expect(items[1].occurrence == dt("2026-09-26", hour: 9, minute: 0))
    }

    @Test("an event that started before the window still shows on its days inside it")
    func multiDayStartsBeforeWindow() {
        let start = cal.startOfDay(for: d("2026-09-01"))
        let e = event("t", "Long", start: start, end: cal.startOfDay(for: d("2026-09-10")), isAllDay: true)
        let items = build(events: [e])
        #expect(items.first.map { iso($0.displayDate) } == "2026-09-06")
        #expect(items.last.map { iso($0.displayDate) } == "2026-09-10")
    }

    @Test("each occurrence of a multi-day series spans its own days")
    func multiDayRecurring() {
        // EventKit hands over one event per occurrence, all with the series id.
        let occurrences = [("2026-09-21", "2026-09-22"), ("2026-09-28", "2026-09-29")].map { first, last in
            event("t", "Retreat", start: cal.startOfDay(for: d(first)), end: cal.startOfDay(for: d(last)), isAllDay: true)
        }
        let items = build(events: occurrences)
        #expect(items.map { iso($0.displayDate) } == ["2026-09-21", "2026-09-22", "2026-09-28", "2026-09-29"])
    }

    // MARK: - Normal rows

    @Test("a normal event and reminder inside the range appear at their own date, in order")
    func normalEventAndReminder() {
        let items = build(events: [event("e1", "Standup", start: d("2026-09-25"))],
                          reminders: [reminder("r1", "Pay rent", due: d("2026-09-27"))])

        #expect(items.count == 2)
        #expect(items[0].kind == .event(Event(id: "apple-e1", title: "Standup", start: d("2026-09-25"))))
        #expect(items[0].occurrence == d("2026-09-25"))
        #expect(items[0].displayDate == d("2026-09-25"))
        #expect(items[0].isOverdue == false)
        #expect(items[0].isCompleted == false)
        #expect(items[0].isRecurring == false)
        #expect(items[0].title == "Standup")
        #expect(items[1].kind == .reminder(Reminder(id: "apple-r1", title: "Pay rent", dueDate: d("2026-09-27"))))
        #expect(items[1].displayDate == d("2026-09-27"))
        #expect(items[1].title == "Pay rent")
    }

    @Test("id is '<item id>-<occurrence timeIntervalSince1970>'")
    func idScheme() {
        let first = build(reminders: [reminder("r1", "Trash", due: d("2026-09-21"))]).first!

        #expect(first.id == "apple-r1-\(first.occurrence.timeIntervalSince1970)")
    }

    @Test("an incomplete reminder with no due date never appears")
    func reminderWithoutDueDate() {
        #expect(build(reminders: [reminder("s", "Someday")]).isEmpty)
    }

    // MARK: - Completed reminders

    @Test("a completed one-off appears at its due date, never overdue, even when that date is in the past")
    func completedOneOffAppearsAtDueDate() {
        let future = reminder("c1", "Done later", due: d("2026-09-22"), done: true)
        let past = reminder("c2", "Done earlier", due: d("2026-09-10"), done: true)

        let items = build(reminders: [future, past])

        #expect(items.map(\.title) == ["Done earlier", "Done later"])
        #expect(items.allSatisfy { $0.isCompleted && !$0.isOverdue })
        #expect(items[0].displayDate == d("2026-09-10"))
        #expect(items[1].displayDate == d("2026-09-22"))
    }

    @Test("a completed reminder outside the display range, or without a due date, is not shown")
    func completedOutsideRangeOrWithoutDueDate() {
        // 2026-08-01 is before the display range.
        let old = reminder("o", "Old", due: d("2026-08-01"), done: true)
        let undated = reminder("u", "Undated", done: true)

        #expect(build(reminders: [old, undated]).isEmpty)
    }

    @Test("a completed item sorts after incomplete items on the same day, even when it is earlier in the day")
    func completedSortsLastWithinDay() {
        let completed = reminder("a", "Completed", due: dt("2026-09-22", hour: 8, minute: 0), done: true)
        let incomplete = reminder("b", "Incomplete", due: dt("2026-09-22", hour: 17, minute: 0))
        let noon = event("c", "Event", start: dt("2026-09-22", hour: 12, minute: 0))

        let items = build(events: [noon], reminders: [completed, incomplete])

        #expect(items.map(\.title) == ["Event", "Incomplete", "Completed"])
    }

    // MARK: - Overdue pinning

    @Test("an incomplete one-off due yesterday is overdue, pinned to start of today, keeping its real occurrence")
    func overdueYesterday() {
        let due = dt("2026-09-19", hour: 15, minute: 0)

        let items = build(reminders: [reminder("r1", "Call plumber", due: due)])

        #expect(items.count == 1)
        #expect(items[0].isOverdue)
        #expect(items[0].displayDate == todayStart)
        #expect(items[0].occurrence == due)
        #expect(items[0].id == "apple-r1-\(due.timeIntervalSince1970)")
    }

    @Test("due later today, or earlier today, is not overdue (day granularity)")
    func dueTodayIsNotOverdue() {
        let later = reminder("later", "Later", due: dt("2026-09-20", hour: 15, minute: 0))
        let earlier = reminder("earlier", "Earlier", due: dt("2026-09-20", hour: 8, minute: 0))

        let items = build(reminders: [later, earlier])

        #expect(items.count == 2)
        #expect(items.allSatisfy { !$0.isOverdue })
        #expect(items[0].displayDate == dt("2026-09-20", hour: 8, minute: 0))
        #expect(items[1].displayDate == dt("2026-09-20", hour: 15, minute: 0))
    }

    // MARK: - Events

    @Test("events in the past inside the display window stay at their own date and are never overdue")
    func pastEventsStayPut() {
        let oneOff = event("e1", "Dinner", start: d("2026-09-10"))
        let weekly = [d("2026-09-08"), d("2026-09-15")].map { event("e2", "Class", start: $0) }

        let items = build(events: [oneOff] + weekly)

        #expect(items.allSatisfy { !$0.isOverdue && $0.displayDate == $0.occurrence })
        #expect(items.contains { $0.title == "Dinner" && iso($0.occurrence) == "2026-09-10" })
        #expect(items.contains { $0.title == "Class" && iso($0.occurrence) == "2026-09-08" })
        #expect(items.contains { $0.title == "Class" && iso($0.occurrence) == "2026-09-15" })
    }

    @Test("events are listed only within the display range")
    func eventsOutsideDisplayRange() {
        // Inside the wider load window but before the 14-day display window.
        let old = event("old", "Old event", start: d("2026-08-01"))

        #expect(build(events: [old]).isEmpty)
    }

    // MARK: - Sorting

    @Test("overdue rows sort before today's normal rows, ordered by their real occurrence, then normal by time, then completed")
    func sortOrderWithinToday() {
        let overdueLate = reminder("o2", "Overdue B", due: dt("2026-09-18", hour: 9, minute: 0))
        let overdueEarly = reminder("o1", "Overdue A", due: dt("2026-09-10", hour: 18, minute: 0))
        // Earlier time-of-day than either overdue item's occurrence; must still sort after them.
        let earlyEvent = event("e1", "Early event", start: dt("2026-09-20", hour: 0, minute: 30))
        let lateReminder = reminder("r1", "Late reminder", due: dt("2026-09-20", hour: 14, minute: 0))
        let completed = reminder("c1", "Completed", due: dt("2026-09-20", hour: 7, minute: 0), done: true)
        let tomorrow = event("e2", "Tomorrow", start: dt("2026-09-21", hour: 6, minute: 0))

        let items = build(events: [tomorrow, earlyEvent], reminders: [completed, lateReminder, overdueLate, overdueEarly])

        #expect(items.map(\.title) == ["Overdue A", "Overdue B", "Early event", "Late reminder", "Completed", "Tomorrow"])
        #expect(items.prefix(2).allSatisfy { $0.isOverdue })
    }

    @Test("the sort is a deterministic total order: input order never matters, ties break on id")
    func deterministicOrder() {
        let time = dt("2026-09-22", hour: 9, minute: 0)
        let a = reminder("a", "Same time A", due: time)
        let b = reminder("b", "Same time B", due: time)
        let e = event("e", "Same time E", start: time)
        let overdueA = reminder("oa", "Overdue A", due: d("2026-09-15"))
        let overdueB = reminder("ob", "Overdue B", due: d("2026-09-15"))

        let forward = build(events: [e], reminders: [a, b, overdueA, overdueB])
        let backward = build(events: [e], reminders: [overdueB, overdueA, b, a])

        #expect(forward.map(\.id) == backward.map(\.id))
        // Overdue pair first (tie on occurrence => id), then the three same-time rows by id.
        #expect(forward.map(\.title) == ["Overdue A", "Overdue B", "Same time A", "Same time B", "Same time E"])
    }

    // MARK: - Priority

    @Test("a reminder's agenda item reports its priority level; events and unprioritised reminders report none")
    func agendaItemPriority() {
        let high = reminder("r1", "A", due: d("2026-09-25"), priority: 1)
        let plain = reminder("r2", "B", due: d("2026-09-26"))

        let items = build(events: [event("e1", "C", start: d("2026-09-27"))], reminders: [high, plain])

        #expect(items.map(\.title) == ["A", "B", "C"])
        #expect(items.map(\.priority) == [.high, .none, .none])
    }
}
