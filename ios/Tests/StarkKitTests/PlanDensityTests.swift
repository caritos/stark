import Testing
import Foundation
@testable import StarkKit

@Suite("PlanDensity")
struct PlanDensityTests {
    private let cal = Calendar(identifier: .gregorian)
    /// Sunday 2026-09-20, 10:00 local.
    private var today: Date { dt("2026-09-20", hour: 10) }
    private let month = YearMonth(year: 2026, month0: 8)

    private func dt(_ iso: String, hour: Int) -> Date {
        let c = DateMath.components(iso)
        return cal.date(from: DateComponents(year: c.year, month: c.month0 + 1, day: c.day, hour: hour))!
    }

    private var overdue: AppleReminder { AppleFixtures.reminder("r", title: "Call bank", due: dt("2026-09-18", hour: 9)) }
    private var overdueOnly: AppleSnapshot { AppleFixtures.snapshot(reminders: [overdue]) }
    private func plan(on iso: String) -> PlanBlock {
        PlanBlock(id: "p", reminderID: "apple-r", occurrence: dt("2026-09-18", hour: 9), start: dt(iso, hour: 14), minutes: 30)
    }

    @Test("an overdue task planned inside the grid counts on today and on the planned day")
    func gridCountsPlannedDay() {
        let result = gridDensity(events: [], reminders: [], month: month, today: today,
                                 plans: [plan(on: "2026-09-22")], apple: overdueOnly)
        #expect(result["2026-09-20"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-09-22"] == DayDensity(tasks: 1, events: 0))
        #expect(result.count == 2)
    }

    @Test("the year density counts the planned day too")
    func yearCountsPlannedDay() {
        let result = yearDensity(events: [], reminders: [], year: 2026, today: today,
                                 plans: [plan(on: "2026-10-05")], apple: overdueOnly)
        #expect(result["2026-09-20"] == DayDensity(tasks: 1, events: 0))
        #expect(result["2026-10-05"] == DayDensity(tasks: 1, events: 0))
        #expect(result.count == 2)
    }

    @Test("a lapsed plan adds nothing")
    func lapsedPlanAddsNothing() {
        let plain = gridDensity(events: [], reminders: [], month: month, today: today, apple: overdueOnly)
        let result = gridDensity(events: [], reminders: [], month: month, today: today,
                                 plans: [plan(on: "2026-09-19")], apple: overdueOnly)
        #expect(result == plain)
        #expect(result["2026-09-19"] == nil)
    }

    @Test("empty plans equal the old result on a mixed fixture")
    func emptyPlansUnchanged() {
        let snapshot = AppleFixtures.snapshot(
            events: (14...16).map { AppleFixtures.event("e", title: "Standup", start: dt("2026-09-\($0)", hour: 9)) },
            reminders: [
                overdue,
                AppleFixtures.reminder("d", title: "Daily", due: dt("2026-09-10", hour: 7), isRecurring: true),
                AppleFixtures.reminder("f", title: "Future", due: dt("2026-09-25", hour: 12)),
            ])
        #expect(gridDensity(events: [], reminders: [], month: month, today: today, plans: [], apple: snapshot)
                == gridDensity(events: [], reminders: [], month: month, today: today, apple: snapshot))
        #expect(yearDensity(events: [], reminders: [], year: 2026, today: today, plans: [], apple: snapshot)
                == yearDensity(events: [], reminders: [], year: 2026, today: today, apple: snapshot))
    }

    @Test("a far-dated one-off planned in the grid counts on the planned day")
    func farOneOffCountsOnPlannedDay() {
        let due = dt("2026-12-09", hour: 9)
        let far = AppleFixtures.snapshot(reminders: [AppleFixtures.reminder("far", title: "Far", due: due)])
        let plan = PlanBlock(id: "p", reminderID: "apple-far", occurrence: due, start: dt("2026-09-21", hour: 14), minutes: 30)
        let grid = gridDensity(events: [], reminders: [], month: month, today: today, plans: [plan], apple: far)
        #expect(grid["2026-09-21"] == DayDensity(tasks: 1, events: 0))
        #expect(grid.count == 1)
        let year = yearDensity(events: [], reminders: [], year: 2026, today: today, plans: [plan], apple: far)
        #expect(year["2026-09-21"] == DayDensity(tasks: 1, events: 0))
        #expect(year["2026-12-09"] == DayDensity(tasks: 1, events: 0))
        #expect(year.count == 2)
    }
}
