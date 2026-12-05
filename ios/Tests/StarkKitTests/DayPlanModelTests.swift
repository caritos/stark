import Testing
import Foundation
@testable import StarkKit

struct DayPlanModelTests {
    let cal = Calendar(identifier: .gregorian)

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    /// "Now" is Monday Nov 2 2026, 10:00; the planned day is tomorrow.
    var today: Date { at(2026, 11, 2, 10) }
    var day: Date { at(2026, 11, 3) }

    /// Reminder rows' fixture ids (without the `apple-` prefix).
    func reminderIDs(_ items: [AgendaItem]) -> [String] {
        items.compactMap { if case .reminder(let r) = $0.kind { return AppleFixtures.bareID(r.id) } else { return nil } }
    }
    func task(_ id: String, _ title: String, due: Date, done: Bool = false, repeating: Bool = false) -> AppleReminder {
        AppleFixtures.task(id, title, due: due, done: done, isRecurring: repeating)
    }
    func event(_ id: String, _ title: String, start: Date, end: Date? = nil, isAllDay: Bool = false) -> AppleCalendarEvent {
        AppleFixtures.event(id, title: title, start: start, end: end, isAllDay: isAllDay)
    }
    /// A block for `apple-<reminder>`.
    func plan(_ id: String, _ reminder: String, occ: Date, start: Date, minutes: Int = 30) -> PlanBlock {
        PlanBlock(id: id, reminderID: "apple-\(reminder)", occurrence: occ, start: start, minutes: minutes)
    }

    func make(events: [AppleCalendarEvent] = [], reminders: [AppleReminder], plans: [PlanBlock] = [],
              day: Date? = nil) -> DayPlanModel {
        DayPlanModel.make(day: day ?? self.day, today: today, plans: plans,
                          apple: AppleFixtures.snapshot(events: events, reminders: reminders))
    }

    @Test func trayHoldsOverdueFutureAndUndatedTimeOneOffs() {
        let overdue = task("overdue", "Call bank", due: at(2026, 10, 30, 9))
        let later = task("later", "Renew passport", due: at(2026, 11, 24, 14))
        let allDay = task("allday", "Groceries", due: at(2026, 11, 3))
        let model = make(reminders: [overdue, later, allDay])
        #expect(reminderIDs(model.tray) == ["overdue", "allday", "later"])
        #expect(model.timed.isEmpty)
        let overdueItem = model.tray.first { reminderIDs([$0]) == ["overdue"] }
        #expect(overdueItem?.isOverdue == true)
        #expect(overdueItem?.occurrence == at(2026, 10, 30, 9))
    }

    @Test func oneOffsOutsideLoadRangeAreInTrayAndUndatedAreNot() {
        let ancient = task("ancient", "Old", due: at(2026, 3, 1, 9))
        let farFuture = task("far", "Far", due: at(2027, 6, 1))
        let undated = AppleFixtures.task("undated", "Someday", due: nil)
        let model = make(reminders: [ancient, farFuture, undated])
        #expect(reminderIDs(model.tray) == ["ancient", "far"])
        let ancientItem = model.tray.first { reminderIDs([$0]) == ["ancient"] }
        #expect(ancientItem?.isOverdue == true)
        #expect(ancientItem?.occurrence == at(2026, 3, 1, 9))
        let farItem = model.tray.first { reminderIDs([$0]) == ["far"] }
        #expect(farItem?.isOverdue == false)
        #expect(farItem?.displayDate == at(2027, 6, 1))
    }

    @Test func oneOffAtLookbackEdgeAppearsOnce() {
        // Due just before the load range around the viewed day. The merge already lists it (open
        // overdue reminders show at any age), so the out-of-range pass must not add it again.
        let edge = task("edge", "Edge", due: at(2026, 8, 4, 9))
        let model = make(reminders: [edge])
        #expect(reminderIDs(model.tray) == ["edge"])
    }

    @Test func farOutOfRangeAppleReminderReachesTray() {
        // Planning a day a year ahead: a reminder due next week is before that day's load range
        // and not overdue; one long overdue and one further ahead are outside it too.
        let farDay = at(2027, 11, 3)
        let soon = task("soon", "Soon", due: at(2026, 11, 9))
        let ancient = task("ancient", "Ancient", due: at(2025, 1, 5, 9))
        let further = task("further", "Further", due: at(2028, 6, 1))
        let model = make(reminders: [further, soon, ancient], day: farDay)
        #expect(reminderIDs(model.trayPast) == ["soon", "ancient"])
        #expect(reminderIDs(model.trayFuture) == ["further"])
        #expect(model.tray.first { reminderIDs([$0]) == ["soon"] }?.isOverdue == false)
        #expect(model.tray.first { reminderIDs([$0]) == ["ancient"] }?.isOverdue == true)
        #expect(model.tray.allSatisfy { $0.appleSource != nil })
    }

    @Test func timedTaskDueThatDayIsOnTimelineNotTray() {
        let timed = task("timed", "Dentist prep", due: at(2026, 11, 3, 15))
        let model = make(reminders: [timed])
        #expect(reminderIDs(model.timed) == ["timed"])
        #expect(model.timed.first?.displayDate == at(2026, 11, 3, 15))
        #expect(model.tray.isEmpty)
    }

    @Test func recurringMissIsInTrayOnce() {
        // A daily reminder last open on Oct 30 at 08:00 (Apple keeps one open occurrence).
        let daily = task("daily", "Stretch", due: at(2026, 10, 30, 8), repeating: true)
        let model = make(reminders: [daily])
        #expect(reminderIDs(model.tray) == ["daily"])
        #expect(model.tray.first?.isOverdue == true)
        #expect(model.tray.first?.occurrence == at(2026, 10, 30, 8))
        // Tomorrow's 08:00 occurrence is not listed while the series is open.
        #expect(model.timed.isEmpty)
    }

    @Test func recurringTimedOccurrenceDueThatDayIsTimed() {
        let weekly = task("weekly", "Trash", due: at(2026, 11, 3, 7, 30), repeating: true)
        let model = make(reminders: [weekly])
        #expect(reminderIDs(model.timed) == ["weekly"])
        #expect(model.timed.first?.occurrence == at(2026, 11, 3, 7, 30))
        #expect(model.tray.isEmpty)
    }

    @Test func recurringDateOnlyOccurrenceDueThatDayIsInTray() {
        let weekly = task("weekly", "Water plants", due: at(2026, 11, 3), repeating: true)
        let model = make(reminders: [weekly])
        #expect(reminderIDs(model.tray) == ["weekly"])
        #expect(model.timed.isEmpty)
    }

    @Test func plannedTaskLeavesTray() {
        let overdue = task("overdue", "Call bank", due: at(2026, 10, 30, 9))
        let timed = task("timed", "Dentist prep", due: at(2026, 11, 3, 15))
        let other = task("other", "Groceries", due: at(2026, 11, 3))
        let p1 = plan("p1", "overdue", occ: at(2026, 10, 30, 9), start: at(2026, 11, 3, 9))
        let p2 = plan("p2", "timed", occ: at(2026, 11, 3, 15), start: at(2026, 11, 3, 11), minutes: 45)
        let model = make(reminders: [overdue, timed, other], plans: [p1, p2])
        #expect(reminderIDs(model.tray) == ["other"])
        #expect(model.timed.isEmpty)
        #expect(Set(model.blocks.map(\.id)) == ["p1", "p2"])
    }

    @Test func planOnAnotherDayIsNotABlock() {
        let t = task("t", "Task", due: at(2026, 11, 3))
        let elsewhere = plan("p", "t", occ: at(2026, 11, 3), start: at(2026, 11, 4, 9))
        let model = make(reminders: [t], plans: [elsewhere])
        #expect(model.blocks.isEmpty)
        #expect(reminderIDs(model.tray) == ["t"])
    }

    @Test func completedTaskNeverShown() {
        let doneThatDay = task("d1", "Done", due: at(2026, 11, 3, 9), done: true)
        let doneLongAgo = task("d2", "Ancient done", due: at(2026, 1, 5), done: true)
        let doneFuture = task("d3", "Done early", due: at(2027, 2, 1), done: true)
        let model = make(reminders: [doneThatDay, doneLongAgo, doneFuture])
        #expect(model.tray.isEmpty)
        #expect(model.timed.isEmpty)
    }

    @Test func orphanPlanIgnored() {
        // The Oct 30 occurrence was completed: Apple left a completed copy (new id, old due
        // date) and moved the series on to its next open occurrence, tomorrow 08:00.
        let daily = task("daily", "Stretch", due: at(2026, 11, 3, 8), repeating: true)
        let copy = task("copy", "Stretch", due: at(2026, 10, 30, 8), done: true)
        let cleared = plan("cleared", "daily", occ: at(2026, 10, 30, 8), start: at(2026, 11, 3, 9))
        let gone = plan("gone", "deleted", occ: at(2026, 11, 3), start: at(2026, 11, 3, 10))
        let model = make(reminders: [daily, copy], plans: [cleared, gone])
        #expect(model.blocks.isEmpty)
        // With no block, tomorrow's own 08:00 occurrence is back on the timeline.
        #expect(reminderIDs(model.timed) == ["daily"])
        #expect(model.timed.first?.occurrence == at(2026, 11, 3, 8))
    }

    @Test func lapsedPlanIgnored() {
        let yesterday = at(2026, 11, 1)
        let t = task("t", "Task", due: at(2026, 10, 30, 9))
        let timed = task("timed", "Timed", due: at(2026, 11, 1, 15))
        let p = plan("p", "t", occ: at(2026, 10, 30, 9), start: at(2026, 11, 1, 9))
        let model = make(reminders: [t, timed], plans: [p], day: yesterday)
        #expect(model.blocks.isEmpty)
        #expect(model.tray.isEmpty)
        #expect(model.timed.isEmpty)
    }

    @Test func todayIsPlannable() {
        let t = task("t", "Task", due: at(2026, 10, 30, 9))
        let p = plan("p", "t", occ: at(2026, 10, 30, 9), start: at(2026, 11, 2, 14))
        let model = make(reminders: [t], plans: [p], day: at(2026, 11, 2))
        #expect(model.blocks.map(\.id) == ["p"])
        #expect(model.tray.isEmpty)
    }

    func eventIDs(_ items: [AgendaItem]) -> [String] {
        items.compactMap { if case .event(let e) = $0.kind { return AppleFixtures.bareID(e.id) } else { return nil } }
    }

    @Test func eventsSplitByAllDay() {
        let meeting = event("meeting", "Standup", start: at(2026, 11, 3, 9), end: at(2026, 11, 3, 9, 30))
        let holiday = event("holiday", "Holiday", start: at(2026, 11, 3), isAllDay: true)
        let otherDay = event("other", "Other", start: at(2026, 11, 4, 9))
        let model = make(events: [meeting, holiday, otherDay], reminders: [])
        #expect(eventIDs(model.events) == ["meeting"])
        #expect(eventIDs(model.allDayEvents) == ["holiday"])
        #expect(model.day == day)
    }

    @Test func timedMultiDayEventIsInBannerOnEveryDay() {
        let trip = event("trip", "Conference", start: at(2026, 11, 2, 9), end: at(2026, 11, 5, 17))
        for d in [at(2026, 11, 2), at(2026, 11, 3), at(2026, 11, 5)] {
            let model = make(events: [trip], reminders: [], day: d)
            #expect(eventIDs(model.allDayEvents) == ["trip"])
            #expect(model.events.isEmpty)
        }
    }

    @Test func overnightEventIsInBannerOnBothDays() {
        let party = event("party", "Party", start: at(2026, 11, 2, 22), end: at(2026, 11, 3, 1))
        for d in [at(2026, 11, 2), at(2026, 11, 3)] {
            let model = make(events: [party], reminders: [], day: d)
            #expect(eventIDs(model.allDayEvents) == ["party"])
            #expect(model.events.isEmpty)
        }
    }

    @Test func dailyOvernightSeriesIsOneBannerPerDay() {
        // A daily 22:00-02:00 series: EventKit gives each occurrence, all with the series' id.
        let nights = (1...4).map { d in
            event("night", "Night shift", start: at(2026, 11, d, 22), end: at(2026, 11, d + 1, 2))
        }
        for d in [at(2026, 11, 2), at(2026, 11, 3)] {
            let model = make(events: nights, reminders: [], day: d)
            #expect(eventIDs(model.allDayEvents) == ["night"])
            #expect(model.events.isEmpty)
        }
    }

    @Test func eventEndingAtNextMidnightIsSingleDay() {
        let late = event("late", "Late show", start: at(2026, 11, 3, 22), end: at(2026, 11, 4))
        let model = make(events: [late], reminders: [], day: at(2026, 11, 3))
        #expect(eventIDs(model.events) == ["late"])
        #expect(model.events.first?.occurrence == at(2026, 11, 3, 22))
        #expect(model.allDayEvents.isEmpty)
        // It does not spill onto the next day at all.
        let next = make(events: [late], reminders: [], day: at(2026, 11, 4))
        #expect(next.events.isEmpty)
        #expect(next.allDayEvents.isEmpty)
    }

    @Test func dailyEventEndingAtMidnightIsListedOncePerDay() {
        // A daily 22:00-24:00 series: EventKit gives each occurrence, all with the series' id.
        let nightly = (1...4).map { d in
            event("nightly", "Wind down", start: at(2026, 11, d, 22), end: at(2026, 11, d + 1))
        }
        let model = make(events: nightly, reminders: [], day: at(2026, 11, 3))
        #expect(eventIDs(model.events) == ["nightly"])
        #expect(model.allDayEvents.isEmpty)
    }

    @Test func singleDayTimedEventIsOnTimeline() {
        let lunch = event("lunch", "Lunch", start: at(2026, 11, 3, 12), end: at(2026, 11, 3, 13))
        let model = make(events: [lunch], reminders: [], day: at(2026, 11, 3))
        #expect(eventIDs(model.events) == ["lunch"])
        #expect(model.allDayEvents.isEmpty)
    }

    @Test func trayAndTimedAreOrdered() {
        let older = task("older", "A", due: at(2026, 10, 20, 9))
        let newer = task("newer", "B", due: at(2026, 10, 30, 9))
        let ancient = task("ancient", "C", due: at(2026, 3, 1))
        let soon = task("soon", "D", due: at(2026, 11, 3))
        let later = task("later", "E", due: at(2026, 11, 24, 14))
        let far = task("far", "F", due: at(2027, 6, 1))
        let afternoon = task("pm", "G", due: at(2026, 11, 3, 15))
        let morning = task("am", "H", due: at(2026, 11, 3, 8))
        let model = make(reminders: [far, later, soon, newer, ancient, older, afternoon, morning])
        #expect(reminderIDs(model.tray) == ["ancient", "older", "newer", "soon", "later", "far"])
        #expect(reminderIDs(model.timed) == ["am", "pm"])
    }

    // MARK: Tray panes (PAST | TODAY | FUTURE)

    @Test func panesWhenPlanningTomorrow() {
        let dueToday = task("dueToday", "Pay rent", due: at(2026, 11, 2))
        let recent = task("recent", "Call bank", due: at(2026, 10, 30, 9))
        let older = task("older", "Return book", due: at(2026, 10, 20, 9))
        let ancient = task("ancient", "Old", due: at(2026, 3, 1))
        let water = task("water", "Water plants", due: at(2026, 11, 3))
        let groceries = task("groceries", "Groceries", due: at(2026, 11, 3))
        let timed = task("timed", "Dentist prep", due: at(2026, 11, 3, 15))
        let later = task("later", "Renew passport", due: at(2026, 11, 24, 14))
        let soon = task("soon", "Book flights", due: at(2026, 11, 4))
        let far = task("far", "Far", due: at(2027, 6, 1))
        let model = make(reminders: [far, later, soon, timed, groceries, water, ancient, older, recent, dueToday])
        // A task due today is before the planned day (tomorrow): PAST, newest first.
        #expect(reminderIDs(model.trayPast) == ["dueToday", "recent", "older", "ancient"])
        // Same occurrence: by title.
        #expect(reminderIDs(model.trayToday) == ["groceries", "water"])
        #expect(reminderIDs(model.trayFuture) == ["soon", "later", "far"])
        #expect(reminderIDs(model.timed) == ["timed"])
        // `tray` is still every pane's item, nothing more, nothing less.
        #expect(Set(reminderIDs(model.tray)) == Set(reminderIDs(model.trayPast + model.trayToday + model.trayFuture)))
        #expect(model.tray.count == 9)
    }

    @Test func panesWhenPlanningToday() {
        let dueToday = task("dueToday", "Pay rent", due: at(2026, 11, 2))
        let recent = task("recent", "Call bank", due: at(2026, 10, 30, 9))
        let tomorrow = task("tomorrow", "Groceries", due: at(2026, 11, 3))
        let model = make(reminders: [tomorrow, recent, dueToday], day: at(2026, 11, 2))
        #expect(reminderIDs(model.trayPast) == ["recent"])
        #expect(reminderIDs(model.trayToday) == ["dueToday"])
        #expect(reminderIDs(model.trayFuture) == ["tomorrow"])
    }

    @Test func todayPaneOrdersByTimeThenTitle() {
        // Tasks due on the day at a set time are on the timeline, so TODAY's are date-only and
        // their equal occurrence falls back to the title.
        let a = task("a", "Zebra", due: at(2026, 11, 2))
        let b = task("b", "Apple", due: at(2026, 11, 2))
        let model = make(reminders: [a, b], day: at(2026, 11, 2))
        #expect(reminderIDs(model.trayToday) == ["b", "a"])
    }

    @Test func overduePinnedRowUsesItsMissedOccurrence() {
        // A daily reminder open since Oct 30 08:00, pinned to today's section. Planning today,
        // it is PAST (missed date), not TODAY (pinned display date).
        let daily = task("daily", "Stretch", due: at(2026, 10, 30, 8), repeating: true)
        let model = make(reminders: [daily], day: at(2026, 11, 2))
        #expect(reminderIDs(model.trayPast) == ["daily"])
        #expect(model.trayPast.first?.occurrence == at(2026, 10, 30, 8))
        #expect(model.trayToday.isEmpty)
        #expect(model.trayFuture.isEmpty)
    }

    @Test func emptyPanes() {
        let none = make(reminders: [])
        #expect(none.trayPast.isEmpty && none.trayToday.isEmpty && none.trayFuture.isEmpty && none.tray.isEmpty)
        let onlyFuture = make(reminders: [task("f", "F", due: at(2026, 11, 20))])
        #expect(onlyFuture.trayPast.isEmpty)
        #expect(onlyFuture.trayToday.isEmpty)
        #expect(reminderIDs(onlyFuture.trayFuture) == ["f"])
        // A lapsed day has no tray at all.
        let lapsed = make(reminders: [task("o", "O", due: at(2026, 10, 1))], day: at(2026, 11, 1))
        #expect(lapsed.trayPast.isEmpty && lapsed.trayToday.isEmpty && lapsed.trayFuture.isEmpty)
    }

    // MARK: Done blocks (completed planned tasks stay on the timeline)

    @Test func completedOneOffAndMovedOnSeriesAreDoneBlocks() {
        let planToday = at(2026, 11, 2)
        // A one-off completed in place.
        let oneOff = task("oneOff", "Write report", due: at(2026, 11, 2, 9), done: true)
        // A repeating reminder: today's occurrence was completed, so Apple left a completed copy
        // due today and moved the series on to tomorrow. The series having moved past the plan's
        // occurrence already makes it done; the copy alone deciding it is checked in
        // `DayHistoryTests.recurringCompletedCopyMatchesBySeriesAndDay`.
        let daily = task("daily", "Stretch", due: at(2026, 11, 3, 8), repeating: true)
        let copy = task("copy", "Stretch", due: at(2026, 11, 2, 8), done: true)
        // An earlier completed copy of the same series must not match today's plan twice.
        let oldCopy = task("oldCopy", "Stretch", due: at(2026, 10, 31, 8), done: true)
        let open = task("open", "Open", due: at(2026, 10, 30, 9))
        let pOneOff = plan("pOneOff", "oneOff", occ: at(2026, 11, 2, 9), start: at(2026, 11, 2, 13))
        let pDaily = plan("pDaily", "daily", occ: at(2026, 11, 2, 8), start: at(2026, 11, 2, 9), minutes: 45)
        let pOpen = plan("pOpen", "open", occ: at(2026, 10, 30, 9), start: at(2026, 11, 2, 11))
        let model = make(reminders: [oneOff, daily, copy, oldCopy, open], plans: [pOneOff, pDaily, pOpen, pDaily], day: planToday)
        #expect(model.doneBlocks.map(\.block.id) == ["pDaily", "pOneOff"])
        #expect(model.doneBlocks.map(\.title) == ["Stretch", "Write report"])
        #expect(model.doneCount == 2)
        #expect(model.blocks.map(\.id) == ["pOpen"])
    }

    @Test func sameBlockIDTwiceIsOneBlock() {
        // A plans list holding one block id twice (first wins) is one open block and one done block.
        let open = task("open", "Open", due: at(2026, 11, 3))
        let done = task("done", "Done", due: at(2026, 11, 3), done: true)
        let pOpen = plan("pOpen", "open", occ: at(2026, 11, 3), start: at(2026, 11, 3, 9))
        let pOpenMoved = plan("pOpen", "open", occ: at(2026, 11, 3), start: at(2026, 11, 3, 15))
        let pDone = plan("pDone", "done", occ: at(2026, 11, 3), start: at(2026, 11, 3, 11))
        let model = make(reminders: [open, done], plans: [pOpen, pDone, pOpenMoved, pDone])
        #expect(model.blocks == [pOpen])
        #expect(model.doneBlocks.map(\.id) == ["pDone"])
    }

    @Test func notDoneBlocks() {
        let planToday = at(2026, 11, 2)
        let done = task("done", "Done", due: at(2026, 11, 2), done: true)
        let unplanned = task("unplanned", "No plan", due: at(2026, 11, 2), done: true)
        // A plan for the same task on another day is not a done block of this day.
        let otherDay = plan("otherDay", "done", occ: at(2026, 11, 2), start: at(2026, 11, 3, 9))
        // A plan whose task was deleted.
        let orphan = plan("orphan", "deleted", occ: at(2026, 11, 2), start: at(2026, 11, 2, 9))
        // A series plan whose completed copy is for a different occurrence day (the series is
        // still open on the plan's day).
        let series = task("series", "Stretch", due: at(2026, 11, 2, 8), repeating: true)
        let copy = task("copy", "Stretch", due: at(2026, 11, 1, 8), done: true)
        let seriesPlan = plan("seriesPlan", "series", occ: at(2026, 11, 2, 8), start: at(2026, 11, 2, 10))
        let model = make(reminders: [done, unplanned, series, copy], plans: [otherDay, orphan, seriesPlan], day: planToday)
        #expect(model.doneBlocks.isEmpty)
        #expect(model.doneCount == 0)
    }

    @Test func lapsedDayHasNoDoneBlocks() {
        let done = task("done", "Done", due: at(2026, 11, 1), done: true)
        let p = plan("p", "done", occ: at(2026, 11, 1), start: at(2026, 11, 1, 9))
        #expect(make(reminders: [done], plans: [p], day: at(2026, 11, 1)).doneBlocks.isEmpty)
    }

    @Test func summaryText() {
        #expect(DayPlanModel.summary(done: 3, planned: 2) == "3 DONE - 2 PLANNED")
        #expect(DayPlanModel.summary(done: 1, planned: 0) == "1 DONE")
        #expect(DayPlanModel.summary(done: 0, planned: 2) == nil)
        #expect(DayPlanModel.summary(done: 0, planned: 0) == nil)
    }
}
