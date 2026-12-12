import Testing
import Foundation
@testable import StarkKit

@Suite("Remove This Occurrence for a repeating reminder")
struct ReminderSkipTests {
    /// The current zone: `FakeItemRepository` reads days with `Calendar.current`.
    static var days: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 30,
                   in calendar: Calendar = days) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Saturday 2026-12-12, noon.
    static let today = at(2026, 12, 12, 12, 0)
    static let weekly = RecurrenceRule(frequency: .weekly)

    private func details(due: Date?, rule: RecurrenceRule?, completed: Bool = false, writable: Bool = true,
                         unrepresentable: Bool = false) -> ItemDetails {
        ItemDetails(reminder: Reminder(id: "r", title: "Bins", dueDate: due, isCompleted: completed, recurrence: rule),
                    calendarID: "L1", isWritable: writable, hasUnrepresentableRepeat: unrepresentable)
    }

    private func next(_ due: Date?, _ rule: RecurrenceRule?, today: Date = today,
                      calendar: Calendar = days) -> Date? {
        ReminderSkip.nextDue(details: details(due: due, rule: rule), today: today, calendar: calendar)
    }

    @Test("weekly, due yesterday: next week, same time")
    func weeklyOverdue() {
        #expect(next(Self.at(2026, 12, 11), Self.weekly) == Self.at(2026, 12, 18))
    }

    @Test("weekly Monday and Thursday: the next of the two")
    func weeklyByDay() {
        let rule = RecurrenceRule(frequency: .weekly, byDay: [.monday, .thursday])
        #expect(next(Self.at(2026, 12, 10), rule) == Self.at(2026, 12, 14))
        #expect(next(Self.at(2026, 12, 14), rule) == Self.at(2026, 12, 17))
    }

    /// The expander's weeks start on Sunday; EventKit's likely start on Monday.
    @Test("every 2 weeks over several days including Sunday has none")
    func sundayAcrossWeeks() {
        let sundayMonday = RecurrenceRule(frequency: .weekly, interval: 2, byDay: [.sunday, .monday])
        #expect(next(Self.at(2026, 12, 13), sundayMonday) == nil)
        let mondayThursday = RecurrenceRule(frequency: .weekly, interval: 2, byDay: [.monday, .thursday])
        #expect(next(Self.at(2026, 12, 14), mondayThursday) == Self.at(2026, 12, 17))
        let everyWeek = RecurrenceRule(frequency: .weekly, byDay: [.sunday, .monday])
        #expect(next(Self.at(2026, 12, 13), everyWeek) == Self.at(2026, 12, 14))
    }

    @Test("every 3 days, missed by 7, keeps its phase")
    func everyThreeDays() {
        #expect(next(Self.at(2026, 12, 5), RecurrenceRule(frequency: .daily, interval: 3)) == Self.at(2026, 12, 14))
    }

    @Test("an occurrence today counts when the due date is older")
    func todayIsAnOccurrence() {
        #expect(next(Self.at(2026, 12, 5), Self.weekly) == Self.at(2026, 12, 12))
    }

    @Test("due today or in the future: the one after it")
    func notOverdue() {
        #expect(next(Self.at(2026, 12, 12, 18), Self.weekly) == Self.at(2026, 12, 19, 18))
        #expect(next(Self.at(2026, 12, 20), Self.weekly) == Self.at(2026, 12, 27))
    }

    @Test("a Persian, Islamic or Hebrew phone calendar gives the Gregorian dates",
          arguments: [Calendar.Identifier.persian, .islamicUmmAlQura, .hebrew])
    func otherPhoneCalendar(identifier: Calendar.Identifier) {
        var phone = Calendar(identifier: identifier)
        phone.timeZone = .current
        #expect(next(Self.at(2026, 12, 11), RecurrenceRule(frequency: .monthly), calendar: phone)
            == Self.at(2027, 1, 11))
        #expect(next(Self.at(2026, 12, 11), RecurrenceRule(frequency: .yearly), calendar: phone)
            == Self.at(2027, 12, 11))
        #expect(next(Self.at(2026, 12, 11), Self.weekly, calendar: phone) == Self.at(2026, 12, 18))
    }

    /// New York: 2:30 does not exist on Mar 14, 2027.
    @Test("an occurrence in the skipped spring-forward hour is passed over, never shifted")
    func springForwardGap() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let due = Self.at(2027, 3, 7, 2, 30, in: newYork)
        let today = Self.at(2027, 3, 8, 12, 0, in: newYork)
        #expect(next(due, Self.weekly, today: today, calendar: newYork) == Self.at(2027, 3, 21, 2, 30, in: newYork))
        let ends = RecurrenceRule(frequency: .weekly, until: Self.at(2027, 3, 14, 0, 0, in: newYork))
        #expect(next(due, ends, today: today, calendar: newYork) == nil)
    }

    @Test("a date-only due stays at midnight")
    func dateOnly() {
        #expect(next(Self.at(2026, 12, 11, 0, 0), Self.weekly) == Self.at(2026, 12, 18, 0, 0))
    }

    @Test("the end date is inclusive; past it there is nothing to move to")
    func until() {
        let onIt = RecurrenceRule(frequency: .weekly, until: Self.at(2026, 12, 18, 0, 0))
        let before = RecurrenceRule(frequency: .weekly, until: Self.at(2026, 12, 17, 0, 0))
        #expect(next(Self.at(2026, 12, 11), onIt) == Self.at(2026, 12, 18))
        #expect(next(Self.at(2026, 12, 11), before) == nil)
    }

    @Test("count-limited, every-day, no rule and no due have none")
    func refusedRules() {
        let due = Self.at(2026, 12, 11)
        #expect(next(due, RecurrenceRule(frequency: .weekly, count: 5)) == nil)
        #expect(next(due, RecurrenceRule(frequency: .daily)) == nil)
        #expect(next(due, nil) == nil)
        #expect(next(nil, Self.weekly) == nil)
    }

    @Test("completed, read-only, unrepresentable and events have none")
    func refusedItems() {
        let due = Self.at(2026, 12, 11)
        for refused in [details(due: due, rule: Self.weekly, completed: true),
                        details(due: due, rule: Self.weekly, writable: false),
                        details(due: due, rule: Self.weekly, unrepresentable: true),
                        ItemDetails(calendarID: "L1")] {
            #expect(ReminderSkip.nextDue(details: refused, today: Self.today, calendar: Self.days) == nil)
        }
    }

    @Test("monthly and yearly on day 29 to 31 have none")
    func lateInTheMonth() {
        let monthly = RecurrenceRule(frequency: .monthly)
        #expect(next(Self.at(2026, 12, 31), monthly) == nil)
        #expect(next(Self.at(2026, 11, 29), monthly) == nil)
        #expect(next(Self.at(2028, 2, 29), RecurrenceRule(frequency: .yearly)) == nil)
        #expect(next(Self.at(2026, 12, 11), RecurrenceRule(frequency: .monthly, byMonthDay: [11, 30])) == nil)
    }

    @Test("monthly on the 15th: next month; yearly: next year")
    func monthlyAndYearly() {
        #expect(next(Self.at(2026, 12, 15), RecurrenceRule(frequency: .monthly)) == Self.at(2027, 1, 15))
        #expect(next(Self.at(2026, 12, 11), RecurrenceRule(frequency: .yearly)) == Self.at(2027, 12, 11))
    }

    @Test("an interval above 1 counts calendar months and years, not full ones elapsed")
    func intervalsByCalendarPeriod() {
        // Fourth Monday, every 2 months: Dec 28, then Feb 22 (not Jan 25, not April).
        let fourthMonday = RecurrenceRule(frequency: .monthly, interval: 2,
                                          byPositionalDay: [PositionalDay(position: .fourth, dayType: .weekday(.monday))])
        #expect(next(Self.at(2026, 12, 28), fourthMonday) == Self.at(2027, 2, 22))
        // The 1st and 15th, every 2 months: after Dec 15 comes Feb 1.
        let twice = RecurrenceRule(frequency: .monthly, interval: 2, byMonthDay: [1, 15])
        #expect(next(Self.at(2026, 12, 15), twice) == Self.at(2027, 2, 1))
        // Fourth Thursday of November, every 2 years.
        let thanksgiving = RecurrenceRule(frequency: .yearly, interval: 2,
                                          byPositionalDay: [PositionalDay(position: .fourth, dayType: .weekday(.thursday))])
        #expect(next(Self.at(2026, 11, 26), thanksgiving) == Self.at(2028, 11, 23))
    }

    /// New York, 2027: clocks go forward on Mar 14, so 2:30 does not exist that day.
    @Test("a daylight-saving day keeps the time of day")
    func daylightSaving() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        func date(_ day: Int, _ hour: Int) -> Date { Self.at(2027, 3, day, hour, 30, in: newYork) }
        #expect(next(date(7, 8), Self.weekly, today: date(8, 12), calendar: newYork) == date(14, 8))
        #expect(next(date(13, 2), RecurrenceRule(frequency: .daily, interval: 2), today: date(16, 12),
                     calendar: newYork) == date(17, 2))
    }

    private func row(due: Date) -> AgendaItem {
        mergeAppleItems(snapshot: AppleSnapshot(events: [],
                                                reminders: [AppleFixtures.task("r", due: due, isRecurring: true)]),
                        in: due.addingTimeInterval(-86_400)...due.addingTimeInterval(86_400), today: due).first!
    }

    @Test("the button is offered when there is a date to move to")
    func offered() {
        let item = row(due: Self.at(2026, 12, 11))
        #expect(ItemDeletePrompt.offersRemoveOccurrence(
            item, details: details(due: Self.at(2026, 12, 11), rule: Self.weekly),
            today: Self.today, calendar: Self.days))
        #expect(!ItemDeletePrompt.offersRemoveOccurrence(
            item, details: details(due: Self.at(2026, 12, 11), rule: RecurrenceRule(frequency: .daily)),
            today: Self.today, calendar: Self.days))
    }

    @MainActor
    private func makeRouter(due: Date, rule: RecurrenceRule, readOnly: Bool = false) async throws
        -> (router: ItemRouter, spy: PatchSpy, ref: AppleItemRef) {
        let list = AppleCalendarInfo(id: "L1", title: "Tasks", accountName: "iCloud", colorHex: nil,
                                     isReminderList: true)
        let fake = FakeItemRepository(calendars: [list])
        let ref = try await fake.addReminder(
            NewReminder(title: "Bins", due: due, dueHasTime: true, recurrence: rule), listID: "L1")
        let spy = PatchSpy(inner: fake, readOnly: readOnly)
        let sidecar = ItemSidecar(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("sidecar.json"))
        return (ItemRouter(repository: spy, sidecar: sidecar, destinations: NoDestinations()), spy, ref)
    }

    @MainActor
    @Test("the router writes only the due date")
    func routerWritesDueOnly() async throws {
        let h = try await makeRouter(due: Self.at(2026, 12, 11), rule: Self.weekly)
        var writes = 0
        h.router.onDidWrite = { writes += 1 }
        try await h.router.removeReminderOccurrence(id: "apple-\(h.ref.identifier)",
                                                    occurrence: Self.at(2026, 12, 11), today: Self.today)
        #expect(await h.spy.patches == [ReminderPatch(due: .set(Self.at(2026, 12, 18)))])
        #expect(await h.spy.otherWrites == 0)
        #expect(writes == 1)
    }

    @MainActor
    @Test("a sheet showing an older occurrence than the stored one writes nothing")
    func routerRefusesStaleSheet() async throws {
        // Already moved on to Dec 18; the sheet still shows Dec 11.
        let h = try await makeRouter(due: Self.at(2026, 12, 18), rule: Self.weekly)
        var writes = 0
        h.router.onDidWrite = { writes += 1 }
        await #expect {
            try await h.router.removeReminderOccurrence(id: "apple-\(h.ref.identifier)",
                                                        occurrence: Self.at(2026, 12, 11), today: Self.today)
        } throws: { error in
            if case ItemRouterError.unsupported = error { true } else { false }
        }
        #expect(await h.spy.patches.isEmpty)
        #expect(await h.spy.otherWrites == 0)
        #expect(writes == 0)
    }

    @MainActor
    @Test("with no next date, or a read-only list, the router writes nothing", arguments: [false, true])
    func routerRefuses(readOnly: Bool) async throws {
        let rule = readOnly ? Self.weekly : RecurrenceRule(frequency: .weekly, count: 3)
        let h = try await makeRouter(due: Self.at(2026, 12, 11), rule: rule, readOnly: readOnly)
        var writes = 0
        h.router.onDidWrite = { writes += 1 }
        await #expect {
            try await h.router.removeReminderOccurrence(id: "apple-\(h.ref.identifier)",
                                                    occurrence: Self.at(2026, 12, 11), today: Self.today)
        } throws: { error in
            if case ItemRouterError.unsupported = error { true } else { false }
        }
        #expect(await h.spy.patches.isEmpty)
        #expect(await h.spy.otherWrites == 0)
        #expect(writes == 0)
    }
}

/// The fake repository, recording reminder patches and counting every other change.
private actor PatchSpy: ItemRepository {
    let inner: FakeItemRepository
    let readOnly: Bool
    private(set) var patches: [ReminderPatch] = []
    private(set) var otherWrites = 0

    init(inner: FakeItemRepository, readOnly: Bool) {
        self.inner = inner
        self.readOnly = readOnly
    }

    func addEvent(_ event: NewEvent, calendarID: String) async throws -> AppleItemRef {
        otherWrites += 1
        return try await inner.addEvent(event, calendarID: calendarID)
    }
    func addReminder(_ reminder: NewReminder, listID: String) async throws -> AppleItemRef {
        otherWrites += 1
        return try await inner.addReminder(reminder, listID: listID)
    }
    func details(_ ref: AppleItemRef) async throws -> ItemDetails {
        var details = try await inner.details(ref)
        if readOnly { details.isWritable = false }
        return details
    }
    func update(_ ref: AppleItemRef, event patch: EventPatch) async throws { otherWrites += 1 }
    func update(_ ref: AppleItemRef, reminder patch: ReminderPatch) async throws {
        patches.append(patch)
        try await inner.update(ref, reminder: patch)
    }
    func delete(_ ref: AppleItemRef) async throws { otherWrites += 1 }
    func deleteOccurrence(_ ref: AppleItemRef, on date: Date) async throws { otherWrites += 1 }
    func complete(_ ref: AppleItemRef, on date: Date) async throws { otherWrites += 1 }
    func uncomplete(_ ref: AppleItemRef) async throws { otherWrites += 1 }
    func writableCalendars() async throws -> [AppleCalendarInfo] { try await inner.writableCalendars() }
    func addBatch(events: [(event: NewEvent, calendarID: String)],
                  reminders: [(reminder: NewReminder, listID: String)]) async throws -> [AppleItemRef] {
        otherWrites += 1
        return try await inner.addBatch(events: events, reminders: reminders)
    }
}

private struct NoDestinations: DefaultDestinations {
    var calendarID: String? { nil }
    var listID: String? { nil }
}
