// ios/Tests/StarkKitTests/PlanAgendaTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("PlanAgenda")
struct PlanAgendaTests {
    private let cal = Calendar(identifier: .gregorian)

    /// Fixed "now": Sunday 2026-09-20, 10:00 local.
    private var today: Date { dt("2026-09-20", hour: 10, minute: 0) }
    private var todayStart: Date { cal.startOfDay(for: today) }
    private var display: ClosedRange<Date> { AgendaWindow.range(around: today) }

    private func dt(_ iso: String, hour: Int, minute: Int) -> Date {
        let c = DateMath.components(iso)
        return cal.date(from: DateComponents(year: c.year, month: c.month0 + 1, day: c.day, hour: hour, minute: minute))!
    }

    /// The agenda's Apple rows over the display range, no plans applied.
    private func build(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = []) -> [AgendaItem] {
        mergeAppleItems([], snapshot: AppleFixtures.snapshot(events: events, reminders: reminders),
                        in: display, today: today, calendar: cal)
    }
    private func task(_ id: String, _ title: String, due: Date, done: Bool = false,
                      isRecurring: Bool = false) -> AppleReminder {
        AppleFixtures.task(id, title, due: due, done: done, isRecurring: isRecurring)
    }
    private func snapshot(_ reminders: [AppleReminder]) -> AppleSnapshot {
        AppleFixtures.snapshot(reminders: reminders)
    }

    @Test("an overdue task planned for tomorrow stays overdue today and also appears tomorrow at its planned time")
    func overdueTaskPlannedTomorrowAppearsOnBothDays() {
        let missedAt = dt("2026-09-19", hour: 9, minute: 0)
        let overdue = task("r", "Call bank", due: missedAt)
        let later = task("later", "Later", due: dt("2026-09-21", hour: 15, minute: 0))
        let meeting = AppleFixtures.event("e", title: "Meeting", start: dt("2026-09-21", hour: 10, minute: 0))
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: missedAt,
                             start: dt("2026-09-21", hour: 14, minute: 0), minutes: 30)

        let items = build(events: [meeting], reminders: [overdue, later])
        let result = applyPlans(items, plans: [plan], today: today)

        #expect(result.count == 4)
        let todayRow = result[0]
        #expect(todayRow.displayDate == todayStart)
        #expect(todayRow.isOverdue)
        #expect(todayRow.plan == nil)
        #expect(todayRow.plannedRange == nil)
        #expect(todayRow.id == "apple-r-\(missedAt.timeIntervalSince1970)")

        // Tomorrow: event 10:00, planned task 14:00, reminder 15:00.
        #expect(result[1].id == "apple-" + meeting.id + "-\(dt("2026-09-21", hour: 10, minute: 0).timeIntervalSince1970)")
        let planned = result[2]
        #expect(planned.displayDate == dt("2026-09-21", hour: 14, minute: 0))
        #expect(planned.occurrence == missedAt)
        #expect(planned.isOverdue)
        #expect(planned.plan == plan)
        #expect(planned.plannedRange == dt("2026-09-21", hour: 14, minute: 0)...dt("2026-09-21", hour: 14, minute: 30))
        #expect(planned.id == "apple-r-\(missedAt.timeIntervalSince1970)-plan-p1")
        #expect(planned.id != todayRow.id)
        #expect(result[3].title == "Later")
    }

    @Test("a timed task planned on its own day is moved to the planned time, not duplicated")
    func timedTaskPlannedSameDayReplacesNotDuplicates() {
        let due = dt("2026-09-21", hour: 8, minute: 0)
        let report = task("r", "Write report", due: due)
        let other = task("o", "Other", due: dt("2026-09-21", hour: 11, minute: 0))
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: due,
                             start: dt("2026-09-21", hour: 13, minute: 0), minutes: 60)

        let result = applyPlans(build(reminders: [report, other]), plans: [plan], today: today)

        #expect(result.count == 2)
        #expect(result.map(\.title) == ["Other", "Write report"])
        let planned = result[1]
        #expect(planned.displayDate == dt("2026-09-21", hour: 13, minute: 0))
        #expect(planned.occurrence == due)
        #expect(!planned.isOverdue)
        #expect(planned.plan == plan)
        #expect(planned.id == "apple-r-\(due.timeIntervalSince1970)-plan-p1")
        #expect(report.due == due)
    }

    @Test("a plan whose day has passed is ignored")
    func lapsedPlanIgnored() {
        let missedAt = dt("2026-09-18", hour: 9, minute: 0)
        let overdue = task("r", "Call bank", due: missedAt)
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: missedAt,
                             start: dt("2026-09-19", hour: 14, minute: 0), minutes: 30)

        let items = build(reminders: [overdue])
        let result = applyPlans(items, plans: [plan], today: today)

        #expect(result == items)
        #expect(result.count == 1)
        #expect(result[0].isOverdue)
        #expect(result[0].plan == nil)
    }

    @Test("a completed task gets no planned copy")
    func completedTaskHasNoPlannedCopy() {
        let due = dt("2026-09-21", hour: 9, minute: 0)
        let done = task("r", "Done", due: due, done: true)
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: due,
                             start: dt("2026-09-21", hour: 13, minute: 0), minutes: 30)

        let items = build(reminders: [done])
        let result = applyPlans(items, plans: [plan], today: today)

        #expect(result == items)
        #expect(result.allSatisfy { $0.plan == nil })
    }

    @Test("a plan for another occurrence of the series, or naming an event, matches nothing")
    func planForOtherOccurrenceOrEventIgnored() {
        let due = dt("2026-09-21", hour: 9, minute: 0)
        let open = task("r", "Task", due: due)
        let meeting = AppleFixtures.event("e", title: "Meeting", start: dt("2026-09-21", hour: 10, minute: 0))
        let wrongDay = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: dt("2026-09-22", hour: 9, minute: 0),
                                 start: dt("2026-09-21", hour: 13, minute: 0), minutes: 30)
        let onEvent = PlanBlock(id: "p2", reminderID: "apple-e", occurrence: meeting.start,
                                start: dt("2026-09-21", hour: 15, minute: 0), minutes: 30)

        let items = build(events: [meeting], reminders: [open])
        #expect(applyPlans(items, plans: [wrongDay, onEvent], today: today) == items)
    }

    @Test("with no plans the output equals the input")
    func existingFixturesUnchangedWithoutPlans() {
        let reminders = [
            task("a", "Overdue", due: dt("2026-09-15", hour: 9, minute: 0)),
            task("b", "Daily", due: dt("2026-09-10", hour: 7, minute: 0), isRecurring: true),
            task("c", "Done", due: dt("2026-09-20", hour: 8, minute: 0), done: true),
            task("d", "Future", due: dt("2026-09-25", hour: 12, minute: 0)),
        ]
        // A daily series is one occurrence per day sharing one id, as EventKit gives it.
        let standups = (14...20).map {
            AppleFixtures.event("e1", title: "Standup", start: dt("2026-09-\($0)", hour: 9, minute: 30))
        }
        let events = standups + [
            AppleFixtures.event("e2", title: "Trip", start: cal.startOfDay(for: dt("2026-09-22", hour: 0, minute: 0)),
                                end: cal.startOfDay(for: dt("2026-09-24", hour: 0, minute: 0)), isAllDay: true),
        ]
        let items = build(events: events, reminders: reminders)
        #expect(!items.isEmpty)
        #expect(applyPlans(items, plans: [], today: today) == items)
    }

    @Test("a plan on a repeating reminder's miss disappears once Apple moves it to its next occurrence")
    func planOnMissGoneOnceResolved() {
        let firstMiss = dt("2026-09-17", hour: 9, minute: 0)
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: firstMiss,
                             start: dt("2026-09-21", hour: 8, minute: 0), minutes: 15)
        let missed = [task("r", "Stretch", due: firstMiss, isRecurring: true)]

        let before = applyPlans(build(reminders: missed), plans: [plan], today: today, apple: snapshot(missed))
        #expect(before.contains { $0.plan == plan })

        // Completing it in Reminders: EventKit then holds the series' next occurrence instead.
        let resolved = [task("r", "Stretch", due: dt("2026-09-18", hour: 9, minute: 0), isRecurring: true)]
        let after = applyPlans(build(reminders: resolved), plans: [plan], today: today, apple: snapshot(resolved))
        #expect(after.allSatisfy { $0.plan == nil })
    }

    @Test("an overdue row planned for today sorts at its planned time among the incomplete rows")
    func overdueRowPlannedTodaySortsByPlannedTime() {
        let missedAt = dt("2026-09-19", hour: 9, minute: 0)
        let overdue = task("r", "Overdue", due: missedAt)
        let early = task("early", "Early", due: dt("2026-09-20", hour: 8, minute: 0))
        let late = task("late", "Late", due: dt("2026-09-20", hour: 17, minute: 0))
        let plan = PlanBlock(id: "p1", reminderID: "apple-r", occurrence: missedAt,
                             start: dt("2026-09-20", hour: 12, minute: 0), minutes: 30)

        let result = applyPlans(build(reminders: [overdue, early, late]), plans: [plan], today: today)

        #expect(result.map(\.title) == ["Early", "Overdue", "Late"])
        #expect(result[1].isOverdue)
        #expect(result[1].plan == plan)
        #expect(result[1].displayDate == dt("2026-09-20", hour: 12, minute: 0))
    }

    // MARK: Tasks planned from outside the agenda window

    private func farPlan(_ reminderID: String, occurrence: Date) -> PlanBlock {
        PlanBlock(id: "pf", reminderID: reminderID, occurrence: occurrence,
                  start: dt("2026-09-21", hour: 14, minute: 0), minutes: 30)
    }

    @Test("a far-future one-off planned for tomorrow shows on tomorrow")
    func farFutureOneOffIsSynthesized() {
        let due = dt("2026-12-09", hour: 9, minute: 0) // +80 days
        let far = task("far", "Far", due: due)
        let plan = farPlan("apple-far", occurrence: due)
        let items = build(reminders: [far])
        #expect(items.isEmpty)
        let result = applyPlans(items, plans: [plan], today: today, apple: snapshot([far]))
        #expect(result.count == 1)
        #expect(result.first?.plan == plan)
        #expect(result.first?.occurrence == due)
        #expect(result.first?.displayDate == plan.start)
        #expect(result.first?.isOverdue == false)
    }

    /// The merge lists an open Apple reminder overdue at any age, so this pins the synthesis
    /// alone, from rows that do not list the reminder.
    @Test("a one-off overdue by more than 90 days planned for tomorrow shows as overdue")
    func longOverdueOneOffIsSynthesized() {
        let due = dt("2026-05-01", hour: 9, minute: 0)
        let old = task("old", "Old", due: due)
        let plan = farPlan("apple-old", occurrence: due)
        let result = applyPlans([], plans: [plan], today: today, apple: snapshot([old]))
        #expect(result.count == 1)
        #expect(result.first?.isOverdue == true)
        #expect(result.first?.occurrence == due)
        #expect(result.first?.plan == plan)
    }

    @Test("completed, mismatched or missing reminders are not synthesized")
    func onlyOpenMatchingOneOffsAreSynthesized() {
        let due = dt("2026-12-09", hour: 9, minute: 0)
        let done = task("done", "Done", due: due, done: true)
        let moved = task("moved", "Moved", due: dt("2026-12-10", hour: 9, minute: 0))
        let plans = [
            PlanBlock(id: "a", reminderID: "apple-done", occurrence: due, start: dt("2026-09-21", hour: 9, minute: 0), minutes: 30),
            PlanBlock(id: "c", reminderID: "apple-moved", occurrence: due, start: dt("2026-09-21", hour: 11, minute: 0), minutes: 30),
            PlanBlock(id: "d", reminderID: "apple-missing", occurrence: due, start: dt("2026-09-21", hour: 12, minute: 0), minutes: 30),
        ]
        let items = build(reminders: [done, moved])
        let result = applyPlans(items, plans: plans, today: today, apple: snapshot([done, moved]))
        #expect(result.allSatisfy { $0.plan == nil })
        #expect(result == items)
    }

    @Test("a lapsed plan for a far one-off is not synthesized")
    func lapsedFarPlanIgnored() {
        let due = dt("2026-12-09", hour: 9, minute: 0)
        let far = task("far", "Far", due: due)
        let plan = PlanBlock(id: "p", reminderID: "apple-far", occurrence: due, start: dt("2026-09-19", hour: 9, minute: 0), minutes: 30)
        #expect(applyPlans([], plans: [plan], today: today, apple: snapshot([far])).isEmpty)
    }
}
