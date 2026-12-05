// ios/Tests/StarkKitTests/GridDensityTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("gridDensity")
struct GridDensityTests {
    private let sept = YearMonth(year: 2026, month0: 8)
    private var today: Date { DateMath.date(from: "2026-09-20") }

    private func d(_ iso: String) -> Date { DateMath.date(from: iso) }

    private func event(_ id: String, _ iso: String) -> AppleCalendarEvent {
        AppleFixtures.event(id, start: d(iso))
    }

    private func reminder(_ id: String, _ iso: String) -> AppleReminder {
        AppleFixtures.reminder(id, due: d(iso))
    }

    private func grid(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = [],
                      month: YearMonth? = nil, today: Date? = nil) -> [String: DayDensity] {
        gridDensity(month: month ?? sept, today: today ?? self.today,
                    apple: AppleFixtures.snapshot(events: events, reminders: reminders))
    }

    @Test("counts land on neighbouring-month cells too, and nothing beyond the grid is counted")
    func countsNeighbours() {
        let events = [
            event("e1", "2026-08-31"),
            event("e2", "2026-09-15"),
            event("e3", "2026-10-02"),
            event("e4", "2026-10-20"),
        ]
        let reminders = [
            reminder("r1", "2026-09-25"),
            reminder("r2", "2026-10-05"),
        ]

        let result = grid(events: events, reminders: reminders)

        #expect(result["2026-08-31"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2026-09-15"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2026-09-25"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-10-02"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2026-10-05"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-10-20"] == nil)
        #expect(result.count == 5)
    }

    @Test("items on the first and last cell count; 23:59:59 before the first and 00:00 after the last do not")
    func gridEdgesAreExact() {
        let cal = Calendar(identifier: .gregorian)
        let cells = MonthGrid.days(for: sept)
        let first = cal.startOfDay(for: cells[0].date)
        let last = cal.startOfDay(for: cells[cells.count - 1].date)
        let afterLast = cal.date(byAdding: .day, value: 1, to: last)!
        let events = [
            AppleFixtures.event("before", start: first.addingTimeInterval(-1)),
            AppleFixtures.event("first", start: first),
            AppleFixtures.event("last", start: afterLast.addingTimeInterval(-1)),
            AppleFixtures.event("after", start: afterLast),
        ]
        // Completed reminders (never pinned to today) on the same four instants.
        let reminders = events.map {
            AppleFixtures.reminder("r-\($0.id)", due: $0.start, isCompleted: true, completedAt: $0.start)
        }

        let result = grid(events: events, reminders: reminders)

        #expect(cells[0].iso == "2026-08-30")
        #expect(result == [
            cells[0].iso: DayDensity(tasks: 1, events: 1),
            cells[cells.count - 1].iso: DayDensity(tasks: 1, events: 1),
        ])
    }

    @Test("an overdue reminder counts on today's cell, not its missed day")
    func overdueCountsOnToday() {
        let reminders = [reminder("r1", "2026-09-01")]

        let result = grid(reminders: reminders)

        #expect(result["2026-09-20"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-09-01"] == nil)
    }

    @Test("an overdue reminder counts on today's cell even when today is a neighbouring-month cell")
    func overdueCountsOnTodayInNeighbourCell() {
        // October 2026's grid runs Sep 27 - Nov 7, so 2026-09-30 is a September cell on it.
        let october = YearMonth(year: 2026, month0: 9)
        let reminders = [reminder("r1", "2026-09-01")]

        let result = grid(reminders: reminders, month: october, today: d("2026-09-30"))

        #expect(result["2026-09-30"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-09-01"] == nil)
    }

    @Test("an overdue reminder is not counted when today is outside the grid range")
    func overdueIgnoredWhenTodayOutside() {
        let reminders = [reminder("r1", "2026-09-01")]

        let result = grid(reminders: reminders, month: YearMonth(year: 2026, month0: 11))

        #expect(result.isEmpty)
    }

    // MARK: per-day event colours

    private func appleEvent(_ id: String, cal: String, hex: String?, day: String = "2026-09-15", hour: Double = 2) -> AppleCalendarEvent {
        let info = AppleCalendarInfo(id: cal, title: cal, accountName: "a", colorHex: hex, isReminderList: false)
        // `d` is 12:00 local, so `hour` (a local clock hour) is applied relative to noon.
        let start = d(day).addingTimeInterval((hour - 12) * 3600)
        return AppleCalendarEvent(id: id, title: id, notes: nil, location: nil, url: nil,
                                  start: start, end: start.addingTimeInterval(3600), isAllDay: false, calendar: info)
    }

    private func colors(_ events: [AppleCalendarEvent]) -> [UInt32] {
        grid(events: events)["2026-09-15"]?.eventColors ?? []
    }

    @Test("two calendars on one day give both colours in first-seen order")
    func eventColorsTwoCalendars() {
        #expect(colors([appleEvent("a", cal: "c1", hex: "#FF0000", hour: 9),
                        appleEvent("b", cal: "c2", hex: "#00FF00", hour: 9.2)]) == [0xFF0000, 0x00FF00])
    }

    @Test("the same calendar twice gives one colour")
    func eventColorsDedup() {
        #expect(colors([appleEvent("a", cal: "c1", hex: "#FF0000", hour: 9),
                        appleEvent("b", cal: "c1", hex: "#FF0000", hour: 9.2)]) == [0xFF0000])
    }

    @Test("six distinct calendars give exactly five colours")
    func eventColorsCap() {
        let evs = (0..<6).map { appleEvent("e\($0)", cal: "c\($0)", hex: String(format: "#0000%02X", $0 + 1), hour: 9 + Double($0) * 0.1) }
        #expect(colors(evs) == (1...5).map { UInt32($0) })
    }

    @Test("an event whose calendar has no colour counts but contributes none")
    func eventColorsUncoloured() {
        let r = grid(events: [event("e1", "2026-09-15")])
        #expect(r["2026-09-15"]?.events == 1)
        #expect(r["2026-09-15"]?.eventColors == [])
    }

    @Test("a day with only a reminder has no event colours")
    func eventColorsReminderOnly() {
        let r = grid(reminders: [reminder("r", "2026-09-25")])
        #expect(r["2026-09-25"]?.eventColors == [])
    }

    @Test("a single event carries its calendar colour")
    func singleEventColor() {
        #expect(colors([appleEvent("a", cal: "c1", hex: "#FF0000")]) == [0xFF0000])
    }

    @Test("two calendars sharing one colour dedupe to one")
    func eventColorsSharedColour() {
        #expect(colors([appleEvent("a", cal: "c1", hex: "#FF0000", hour: 9),
                        appleEvent("b", cal: "c2", hex: "#FF0000", hour: 9.2)]) == [0xFF0000])
    }

    @Test("an uncoloured event after a coloured one adds nothing")
    func eventColorsUncolouredAfter() {
        let r = grid(events: [appleEvent("a", cal: "c1", hex: "#FF0000", hour: 9),
                              appleEvent("b", cal: "c2", hex: nil, hour: 9.2)])["2026-09-15"]
        #expect(r?.events == 2)
        #expect(r?.eventColors == [0xFF0000])
    }
}
