// ios/Tests/StarkKitTests/ReminderCompletionTests.swift
import Testing
import Foundation
@testable import StarkKit

/// The fake repository, recording due patches and completions, and failing or lying on demand.
private actor SpyRepository: ItemRepository {
    let inner: FakeItemRepository
    private(set) var patchedDues: [Date] = []
    private(set) var completions: [Date] = []
    private var readOnly = false
    private var failDetails = false
    private var failComplete = false
    private var failPutBack = false
    /// How long each successive `update` waits before it writes, to force two completions to overlap.
    private var updateDelays: [Duration] = []
    private(set) var updatesStarted = 0

    init(inner: FakeItemRepository) { self.inner = inner }
    func setReadOnly() { readOnly = true }
    func setFailDetails() { failDetails = true }
    func setFailComplete() { failComplete = true }
    func setFailPutBack() { failPutBack = true }
    func setUpdateDelays(_ delays: [Duration]) { updateDelays = delays }

    func addEvent(_ event: NewEvent, calendarID: String) async throws -> AppleItemRef {
        try await inner.addEvent(event, calendarID: calendarID)
    }
    func addReminder(_ reminder: NewReminder, listID: String) async throws -> AppleItemRef {
        try await inner.addReminder(reminder, listID: listID)
    }
    func details(_ ref: AppleItemRef) async throws -> ItemDetails {
        if failDetails { throw ItemRepositoryError.saveFailed("unreadable") }
        var details = try await inner.details(ref)
        if readOnly { details.isWritable = false }
        return details
    }
    func update(_ ref: AppleItemRef, event patch: EventPatch) async throws { try await inner.update(ref, event: patch) }
    func update(_ ref: AppleItemRef, reminder patch: ReminderPatch) async throws {
        if case .set(let due) = patch.due { patchedDues.append(due) }
        updatesStarted += 1
        if failPutBack, updatesStarted > 1 { throw ItemRepositoryError.saveFailed("put-back failed") }
        if !updateDelays.isEmpty { try await Task.sleep(for: updateDelays.removeFirst()) }
        try await inner.update(ref, reminder: patch)
    }
    func delete(_ ref: AppleItemRef) async throws { try await inner.delete(ref) }
    func deleteOccurrence(_ ref: AppleItemRef, on date: Date) async throws {
        try await inner.deleteOccurrence(ref, on: date)
    }
    func complete(_ ref: AppleItemRef, on date: Date) async throws {
        completions.append(date)
        if readOnly { throw ItemRepositoryError.notWritable }
        if failComplete { throw ItemRepositoryError.saveFailed("disk full") }
        try await inner.complete(ref, on: date)
    }
    func uncomplete(_ ref: AppleItemRef) async throws { try await inner.uncomplete(ref) }
    func writableCalendars() async throws -> [AppleCalendarInfo] { await inner.writableCalendars() }
    func addBatch(events: [(event: NewEvent, calendarID: String)],
                  reminders: [(reminder: NewReminder, listID: String)]) async throws -> [AppleItemRef] {
        try await inner.addBatch(events: events, reminders: reminders)
    }
}

@Suite("Completing a missed every-day reminder")
struct ReminderCompletionTests {
    static let list = AppleCalendarInfo(id: "L1", title: "Tasks", accountName: "iCloud", colorHex: nil,
                                        isReminderList: true)
    static let daily = RecurrenceRule(frequency: .daily)

    /// The current zone: `FakeItemRepository` reads days with `Calendar.current`.
    static var days: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        days.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    /// "Now" is Nov 24 at 7:00 unless given.
    private func seed(due: Date, hasTime: Bool = true, rule: RecurrenceRule = daily, now: Date = at(24, 7))
        async throws -> (spy: SpyRepository, fake: FakeItemRepository, ref: AppleItemRef) {
        let fake = FakeItemRepository(calendars: [Self.list], now: { now })
        let ref = try await fake.addReminder(
            NewReminder(title: "Pills", due: due, dueHasTime: hasTime, recurrence: rule), listID: "L1")
        return (SpyRepository(inner: fake), fake, ref)
    }

    private func complete(_ spy: SpyRepository, _ ref: AppleItemRef, on date: Date, now: Date = at(24, 7),
                          calendar: Calendar = days) async throws {
        try await completeReminder(ref, on: date, repository: spy, now: now, calendar: calendar)
    }

    @Test("a timed miss checked off before its time leaves the next one tomorrow")
    func timedMissBeforeItsTime() async throws {
        let h = try await seed(due: Self.at(21, 8, 30))
        try await complete(h.spy, h.ref, on: Self.at(21, 8, 30))
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8, 30))
        let copies = await h.fake.allReminders.filter(\.isCompleted)
        #expect(copies.map(\.dueDate) == [Self.at(24, 8, 30)])
        #expect(await h.spy.patchedDues == [Self.at(24, 8, 30)])
    }

    @Test("a timed miss checked off after its time needs no extra write")
    func timedMissAfterItsTime() async throws {
        let now = Self.at(24, 10)
        let h = try await seed(due: Self.at(21, 8), now: now)
        try await complete(h.spy, h.ref, on: Self.at(21, 8), now: now)
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8))
        #expect(await h.spy.patchedDues.isEmpty)
        #expect(await h.spy.completions == [Self.at(21, 8)])
    }

    @Test("a date-only miss leaves the next one tomorrow")
    func dateOnlyMiss() async throws {
        let h = try await seed(due: Self.at(21), hasTime: false)
        try await complete(h.spy, h.ref, on: Self.at(21))
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25))
        #expect(await h.spy.patchedDues.isEmpty)
    }

    @Test("a second commit with the missed date changes nothing")
    func secondCommitChangesNothing() async throws {
        let h = try await seed(due: Self.at(21, 8))
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        let before = await h.fake.allReminders.sorted { $0.id < $1.id }
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(await h.fake.allReminders.sorted { $0.id < $1.id } == before)
        #expect(await h.spy.patchedDues.count == 1)
    }

    @Test("an occurrence older than the current due date completes nothing")
    func staleOccurrence() async throws {
        let h = try await seed(due: Self.at(22, 8))
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(22, 8))
        #expect(await h.fake.itemCount == 1)
        #expect(await h.spy.patchedDues.isEmpty)
    }

    @Test("a repeat ending today is still moved to today")
    func untilTodayIsMoved() async throws {
        let h = try await seed(due: Self.at(21, 8),
                               rule: RecurrenceRule(frequency: .daily, until: Self.at(24)))
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(await h.spy.patchedDues == [Self.at(24, 8)])
        let reminder = try await h.fake.details(h.ref).reminder
        #expect(reminder?.isCompleted == true)
        #expect(reminder?.dueDate == Self.at(24, 8))
    }

    @Test("count-limited, ended, other repeats and a miss of today are a plain complete",
          arguments: [
            (RecurrenceRule(frequency: .daily, count: 5), 21),
            (RecurrenceRule(frequency: .daily, until: at(23)), 21),
            (RecurrenceRule(frequency: .weekly), 21),
            (RecurrenceRule(frequency: .daily, interval: 2), 21),
            (daily, 24),
          ])
    func plainComplete(rule: RecurrenceRule, day: Int) async throws {
        let h = try await seed(due: Self.at(day, 8), rule: rule)
        try await complete(h.spy, h.ref, on: Self.at(day, 8))
        #expect(await h.spy.patchedDues.isEmpty)
        #expect(await h.spy.completions == [Self.at(day, 8)])
    }

    @Test("a repeat Stark can't represent is a plain complete")
    func unrepresentableIsPlain() async throws {
        let h = try await seed(due: Self.at(21, 8))
        await h.fake.markUnrepresentableRepeat(h.ref.identifier)
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(await h.spy.patchedDues.isEmpty)
    }

    @Test("an already completed reminder is not moved")
    func completedIsNotMoved() async throws {
        let h = try await seed(due: Self.at(21, 8), rule: RecurrenceRule(frequency: .daily, until: Self.at(24)))
        try await h.fake.complete(h.ref, on: Self.at(21, 8))
        try await h.fake.complete(h.ref, on: Self.at(24, 8))
        #expect(try await h.fake.details(h.ref).reminder?.isCompleted == true)
        try await h.fake.update(h.ref, reminder: ReminderPatch(due: .set(Self.at(21, 8))))
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(await h.spy.patchedDues.isEmpty)
    }

    @Test("a read-only list throws notWritable and nothing is moved")
    func readOnly() async throws {
        let h = try await seed(due: Self.at(21, 8))
        await h.spy.setReadOnly()
        await #expect(throws: ItemRepositoryError.notWritable) {
            try await complete(h.spy, h.ref, on: Self.at(21, 8))
        }
        #expect(await h.spy.patchedDues.isEmpty)
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(21, 8))
    }

    @Test("a failed details read falls through to the plain complete")
    func unreadableDetails() async throws {
        let h = try await seed(due: Self.at(21, 8))
        await h.spy.setFailDetails()
        try await complete(h.spy, h.ref, on: Self.at(21, 8))
        #expect(await h.spy.completions == [Self.at(21, 8)])
        #expect(await h.spy.patchedDues.isEmpty)
    }

    @Test("a failed complete puts the due date back")
    func failedCompleteRestoresDue() async throws {
        let h = try await seed(due: Self.at(21, 8))
        await h.spy.setFailComplete()
        await #expect(throws: ItemRepositoryError.saveFailed("disk full")) {
            try await complete(h.spy, h.ref, on: Self.at(21, 8))
        }
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(21, 8))
    }

    /// New York, 2027: clocks go forward on Mar 14 and back on Nov 7.
    @Test("the moved due keeps the wall-clock time across a daylight-saving change",
          arguments: [(3, 13), (11, 6)])
    func daylightSaving(month: Int, day: Int) async throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        func date(_ day: Int, _ hour: Int) -> Date {
            newYork.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
        }
        let h = try await seed(due: date(day, 8), now: date(day + 1, 7))
        try await complete(h.spy, h.ref, on: date(day, 8), now: date(day + 1, 7), calendar: newYork)
        #expect(await h.spy.patchedDues == [date(day + 1, 8)])
    }

    @Test("a due time in the skipped spring-forward hour is not moved")
    func skippedHour() async throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            newYork.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
        }
        // 2:30 does not exist on Mar 14, 2027.
        let h = try await seed(due: date(13, 2, 30), now: date(14, 1, 0))
        try await complete(h.spy, h.ref, on: date(13, 2, 30), now: date(14, 1, 0), calendar: newYork)
        #expect(await h.spy.patchedDues.isEmpty)
        #expect(await h.spy.completions == [date(13, 2, 30)])
    }

    @Test("a watch check queued since yesterday leaves today's occurrence open")
    func queuedWatchCheck() async throws {
        let h = try await seed(due: Self.at(23, 8))
        let handler = WatchCommandHandler(repository: h.spy, destinations: { (nil, nil) },
                                          applied: InMemoryAppliedIDStore(), now: { Self.at(24, 7) })
        let reply = await handler.handle(WatchEnvelope(
            id: UUID(), sentAt: Self.at(23, 10),
            command: .complete(identifier: h.ref.identifier, externalID: nil, occurrence: Self.at(23, 8))))
        #expect(reply == .done(notice: nil, warning: nil))
        #expect(await h.spy.patchedDues.isEmpty)
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(24, 8))
        #expect(try await h.fake.details(h.ref).reminder?.isCompleted == false)
    }

    @MainActor
    @Test("ItemRouter.complete moves a timed miss to today and reports one write")
    func router() async throws {
        let h = try await seed(due: Self.at(21, 8))
        let sidecar = ItemSidecar(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("sidecar.json"))
        let router = ItemRouter(repository: h.spy, sidecar: sidecar, destinations: NoDestinations())
        var writes = 0
        router.onDidWrite = { writes += 1 }
        try await router.complete(id: "apple-\(h.ref.identifier)", on: Self.at(21, 8), now: Self.at(24, 7))
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8))
        #expect(writes == 1)
    }

    @Test("the watch's complete gives the same result")
    func watch() async throws {
        let h = try await seed(due: Self.at(21, 8))
        let handler = WatchCommandHandler(repository: h.spy, destinations: { (nil, nil) },
                                          applied: InMemoryAppliedIDStore(), now: { Self.at(24, 7) })
        let reply = await handler.handle(WatchEnvelope(
            id: UUID(), sentAt: Self.at(24, 7),
            command: .complete(identifier: h.ref.identifier, externalID: nil, occurrence: Self.at(21, 8))))
        #expect(reply == .done(notice: nil, warning: nil))
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8))
    }

    // MARK: Two completions at once (#131)

    /// Starts `second` while the first completion is between reading the reminder and moving it.
    private func overlap(_ spy: SpyRepository, first: @escaping @Sendable () async throws -> Void,
                         second: @escaping @Sendable () async throws -> Void) async throws {
        await spy.setUpdateDelays([.milliseconds(100), .milliseconds(300)])
        let running = Task { try await first() }
        while await spy.updatesStarted == 0 { try await Task.sleep(for: .milliseconds(1)) }
        try await second()
        try await running.value
    }

    @Test("two completions at once leave one completed copy and the next one tomorrow")
    func concurrentCompletions() async throws {
        let h = try await seed(due: Self.at(21, 8, 30))
        let commit: @Sendable () async throws -> Void = {
            try await completeReminder(h.ref, on: Self.at(21, 8, 30), repository: h.spy, now: Self.at(24, 7),
                                       calendar: Self.days)
        }
        try await overlap(h.spy, first: commit, second: commit)
        #expect(await h.fake.allReminders.filter(\.isCompleted).count == 1)
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8, 30))
    }

    @Test("the phone's checkbox and the watch at once leave one completed copy")
    func concurrentPhoneAndWatch() async throws {
        let h = try await seed(due: Self.at(21, 8, 30))
        let handler = WatchCommandHandler(repository: h.spy, destinations: { (nil, nil) },
                                          applied: InMemoryAppliedIDStore(), now: { Self.at(24, 7) })
        try await overlap(h.spy, first: {
            try await completeReminder(h.ref, on: Self.at(21, 8, 30), repository: h.spy, now: Self.at(24, 7),
                                       calendar: Self.days)
        }, second: {
            let reply = await handler.handle(WatchEnvelope(sentAt: Self.at(24, 7), command: .complete(
                identifier: h.ref.identifier, externalID: nil, occurrence: Self.at(21, 8, 30))))
            #expect(reply == .done(notice: nil, warning: nil))
        })
        #expect(await h.fake.allReminders.filter(\.isCompleted).count == 1)
        #expect(try await h.fake.details(h.ref).reminder?.dueDate == Self.at(25, 8, 30))
    }

    // MARK: Rows after a failed completion (#131)

    @MainActor
    private func failedRouterComplete(putBackFails: Bool) async throws -> (reloads: Int, error: ItemRouterError?) {
        let h = try await seed(due: Self.at(21, 8, 30))
        await h.spy.setFailComplete()
        if putBackFails { await h.spy.setFailPutBack() }
        let router = ItemRouter(repository: h.spy, sidecar: ItemSidecar(fileURL: FileManager.default.temporaryDirectory
                                    .appendingPathComponent(UUID().uuidString)),
                                destinations: NoDestinations(), calendar: Self.days)
        var reloads = 0
        router.onDidWrite = { reloads += 1 }
        do {
            try await router.complete(id: ItemOrigin.modelID(for: h.ref), on: Self.at(21, 8, 30), now: Self.at(24, 7))
            return (reloads, nil)
        } catch {
            return (reloads, error as? ItemRouterError)
        }
    }

    @Test("a failed put-back reloads the rows and still says why completing failed")
    @MainActor
    func failedPutBackReloads() async throws {
        let result = try await failedRouterComplete(putBackFails: true)
        #expect(result.reloads == 1)
        #expect(result.error == .apple(.saveFailed("disk full")))
    }

    @Test("a failed completion that was put back reloads nothing")
    @MainActor
    func failedAndPutBackDoesNotReload() async throws {
        let result = try await failedRouterComplete(putBackFails: false)
        #expect(result.reloads == 0)
        #expect(result.error == .apple(.saveFailed("disk full")))
    }
}

private struct NoDestinations: DefaultDestinations {
    var calendarID: String? { nil }
    var listID: String? { nil }
}
