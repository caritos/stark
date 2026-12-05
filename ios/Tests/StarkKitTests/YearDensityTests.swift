// ios/Tests/StarkKitTests/YearDensityTests.swift
import Testing
import Foundation
@testable import StarkKit

@Suite("yearDensity")
struct YearDensityTests {
    private let cal = Calendar(identifier: .gregorian)
    private var today: Date { DateMath.date(from: "2026-09-20") }

    private func d(_ iso: String) -> Date { DateMath.date(from: iso) }

    private func event(_ id: String, _ iso: String) -> AppleCalendarEvent {
        AppleFixtures.event(id, start: d(iso))
    }

    private func reminder(_ id: String, _ iso: String, completed: Bool = false, isRecurring: Bool = false) -> AppleReminder {
        AppleFixtures.reminder(id, due: d(iso), isCompleted: completed, isRecurring: isRecurring)
    }

    private func counts(year: Int, events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = []) -> [String: DayDensity] {
        yearDensity(events: [], reminders: [], year: year, today: today, calendar: cal,
                    apple: AppleFixtures.snapshot(events: events, reminders: reminders))
    }

    @Test("the year range runs from the start of Jan 1 to the last second of Dec 31")
    func range() {
        let range = YearGrid.range(year: 2026)

        #expect(range.lowerBound == cal.startOfDay(for: d("2026-01-01")))
        #expect(range.upperBound == cal.startOfDay(for: d("2027-01-01")).addingTimeInterval(-1))
        #expect(range.contains(d("2026-12-31")))
        #expect(!range.contains(d("2025-12-31")))
        #expect(!range.contains(d("2027-01-01")))
    }

    @Test("counts land on their days across the year and nothing outside the year is counted")
    func countsAcrossTheYear() {
        let events = [
            event("e0", "2025-12-31"),
            event("e1", "2026-01-01"),
            event("e2", "2026-06-15"),
            event("e3", "2026-12-31"),
            event("e4", "2027-01-01"),
        ]

        let result = counts(year: 2026, events: events, reminders: [reminder("r1", "2026-10-05")])

        #expect(result["2026-01-01"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2026-06-15"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2026-10-05"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-12-31"] == DayDensity(tasks: 0, events: 1))
        #expect(result["2025-12-31"] == nil)
        #expect(result["2027-01-01"] == nil)
        #expect(result.count == 4)
    }

    @Test("an overdue reminder counts on today's day when today is in the year, and nowhere otherwise")
    func overdue() {
        let reminders = [reminder("r1", "2026-09-01")]

        let inYear = counts(year: 2026, reminders: reminders)
        #expect(inYear["2026-09-20"] == DayDensity(tasks: 1, events: 0))
        #expect(inYear["2026-09-01"] == nil)

        let otherYear = counts(year: 2027, reminders: reminders)
        #expect(otherYear.isEmpty)
    }

    @Test("it agrees with gridDensity for the days both cover")
    func agreesWithGridDensity() {
        // A weekly series arrives from EventKit as occurrences sharing one id.
        let weekly = ["2026-09-02", "2026-09-09", "2026-09-16", "2026-09-23", "2026-09-30"].map { event("w", $0) }
        let events = [event("e1", "2026-09-03"), event("e2", "2026-09-03")] + weekly
        let reminders = [reminder("r1", "2026-09-28"), reminder("r2", "2026-09-05")]

        let year = counts(year: 2026, events: events, reminders: reminders)
        let grid = gridDensity(events: [], reminders: [], month: YearMonth(year: 2026, month0: 8), today: today,
                               apple: AppleFixtures.snapshot(events: events, reminders: reminders))

        #expect(!grid.isEmpty)
        for (iso, density) in grid {
            #expect(year[iso] == density)
        }
    }

    // MARK: - Equivalence with the slow, obviously-correct count

    /// The count computed the slow way: the merged Apple rows over exactly `range` with the real
    /// `today`, keep only rows displayed inside `range`, count per ISO day.
    private func slowCounts(
        snapshot: AppleSnapshot,
        range: ClosedRange<Date>,
        today: Date
    ) -> [String: DayDensity] {
        var result: [String: DayDensity] = [:]
        for item in mergeAppleItems([], snapshot: snapshot, in: range, today: today) {
            guard range.contains(item.displayDate) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: item.displayDate)
            let iso = DateMath.isoDate(year: c.year!, month0: c.month! - 1, day: c.day!)
            switch item.kind {
            case .event: result[iso, default: .none].events += 1
            case .reminder: result[iso, default: .none].tasks += 1
            }
        }
        return result
    }

    /// A local wall-clock moment that is deliberately not noon (the `DateMath` default).
    private func at(_ iso: String, hour: Int, minute: Int) -> Date {
        let c = cal.dateComponents([.year, .month, .day], from: d(iso))
        return cal.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: hour, minute: minute))!
    }

    private var mixedSnapshot: AppleSnapshot {
        AppleFixtures.snapshot(
            events: [
                event("weekly-event", "2026-08-03"),
                event("weekly-event", "2026-09-28"),
                event("one-off-2028", "2028-03-14"),
                event("one-off-2025", "2025-06-10"),
            ],
            reminders: [
                // Open reminders: future, missed and long missed, one-off and repeating.
                reminder("daily", "2026-08-01", isRecurring: true),
                reminder("future-2028", "2028-03-10"),
                reminder("future-2026", "2026-11-02"),
                reminder("missed", "2026-09-01"),
                reminder("long-missed", "2025-03-03"),
                reminder("starts-2027", "2027-12-20", isRecurring: true),
                // Completed reminders appear on their due date and are never overdue.
                reminder("done-2028", "2028-05-05", completed: true),
                reminder("done-2025", "2025-06-01", completed: true),
                // A non-noon time on the tested year's first day, and a date-only due date on its last.
                AppleFixtures.reminder("saturday-0930", due: at("2028-01-01", hour: 9, minute: 30)),
                AppleFixtures.reminder("date-only", due: at("2028-12-31", hour: 0, minute: 0), dueHasTime: false),
            ])
    }

    @Test("yearDensity equals the slow count for a future year, the current year, a past year and the boundary days",
          arguments: [
            (2028, "2026-09-20"),  // a future year
            (2027, "2026-09-20"),  // the next year
            (2026, "2026-09-20"),  // today inside the year
            (2025, "2026-09-20"),  // a past year
            (2028, "2027-12-31"),  // today is the day before the year starts
            (2028, "2028-01-01"),  // today is the first day of the year
            (2028, "2028-12-31"),  // today is the last day of the year
            (2028, "2029-01-01"),  // the year is wholly in the past by one day
          ])
    func yearDensityMatchesSlowCount(year: Int, todayISO: String) {
        let now = d(todayISO)
        let expected = slowCounts(snapshot: mixedSnapshot, range: YearGrid.range(year: year), today: now)

        let actual = yearDensity(events: [], reminders: [], year: year, today: now, calendar: cal, apple: mixedSnapshot)

        #expect(!expected.isEmpty, "the dataset should put something in \(year)")
        #expect(actual == expected, "year \(year), today \(todayISO)")
    }

    @Test("gridDensity equals the slow count for a future month grid, the current one and a past one",
          arguments: [
            (YearMonth(year: 2028, month0: 2), "2026-09-20"),  // a future month (neighbours in Feb and Apr)
            (YearMonth(year: 2026, month0: 10), "2026-09-20"), // next month, whose grid still shows Sep days
            (YearMonth(year: 2026, month0: 8), "2026-09-20"),  // today's month
            (YearMonth(year: 2025, month0: 5), "2026-09-20"),  // a past month
            (YearMonth(year: 2028, month0: 2), "2028-02-28"),  // today is inside the grid's leading days
          ])
    func gridDensityMatchesSlowCount(month: YearMonth, todayISO: String) {
        let now = d(todayISO)
        let expected = slowCounts(snapshot: mixedSnapshot, range: MonthGrid.range(for: month, calendar: cal), today: now)

        let actual = gridDensity(events: [], reminders: [], month: month, today: now, calendar: cal, apple: mixedSnapshot)

        #expect(actual == expected, "month \(month), today \(todayISO)")
    }

    @Test("level buckets the total count: 0, 1, 2-3, 4 or more")
    func level() {
        #expect(DayDensity.none.level == 0)
        #expect(DayDensity(tasks: 1, events: 0).level == 1)
        #expect(DayDensity(tasks: 0, events: 1).level == 1)
        #expect(DayDensity(tasks: 1, events: 1).level == 2)
        #expect(DayDensity(tasks: 2, events: 1).level == 2)
        #expect(DayDensity(tasks: 2, events: 2).level == 3)
        #expect(DayDensity(tasks: 5, events: 0).level == 3)
    }
}
