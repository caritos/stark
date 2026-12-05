import Testing
import Foundation
@testable import StarkKit

struct DayPlanModelElsewhereTests {
    let cal = Calendar(identifier: .gregorian)

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    var today: Date { at(2026, 11, 4, 10) }

    func ids(_ items: [AgendaItem]) -> [String] {
        items.compactMap { if case .reminder(let r) = $0.kind { return AppleFixtures.bareID(r.id) } else { return nil } }
    }

    func make(day: Date, reminders: [AppleReminder], elsewhere: [PlanBlock]) -> DayPlanModel {
        DayPlanModel.make(day: day, events: [], reminders: [], plans: [], today: today,
                          plannedElsewhere: elsewhere, apple: AppleFixtures.snapshot(reminders: reminders),
                          calendar: cal)
    }

    @Test func plannedOnAnotherDayLeavesTray() {
        let r = AppleFixtures.task("r", "Pay rent", due: at(2026, 11, 5))
        let block = PlanBlock(id: "p", reminderID: "apple-r", occurrence: at(2026, 11, 5), start: at(2026, 11, 6, 9), minutes: 30)
        #expect(ids(make(day: at(2026, 11, 5), reminders: [r], elsewhere: []).tray) == ["r"])
        #expect(ids(make(day: at(2026, 11, 5), reminders: [r], elsewhere: [block]).tray).isEmpty)
    }

    @Test func lapsedElsewhereBlockDoesNotHide() {
        let r = AppleFixtures.task("r", "Pay rent", due: at(2026, 11, 5))
        let block = PlanBlock(id: "p", reminderID: "apple-r", occurrence: at(2026, 11, 5), start: at(2026, 11, 2, 9), minutes: 30)
        #expect(ids(make(day: at(2026, 11, 5), reminders: [r], elsewhere: [block]).tray) == ["r"])
    }

    @Test func recurringOtherOccurrenceNotHidden() {
        // A daily reminder whose open occurrence is today 08:00.
        let daily = AppleFixtures.task("s", "Stretch", due: at(2026, 11, 4, 8), isRecurring: true)
        let other = PlanBlock(id: "p1", reminderID: "apple-s", occurrence: at(2026, 11, 5, 8), start: at(2026, 11, 6, 9), minutes: 30)
        let same = PlanBlock(id: "p2", reminderID: "apple-s", occurrence: at(2026, 11, 4, 8), start: at(2026, 11, 6, 9), minutes: 30)
        #expect(ids(make(day: at(2026, 11, 5), reminders: [daily], elsewhere: [other]).tray) == ["s"])
        #expect(ids(make(day: at(2026, 11, 5), reminders: [daily], elsewhere: [same]).tray).isEmpty)
    }

    @Test func timedTaskPlannedElsewhereLeavesTimeline() {
        let r = AppleFixtures.task("t", "Call", due: at(2026, 11, 5, 14))
        let block = PlanBlock(id: "p", reminderID: "apple-t", occurrence: at(2026, 11, 5, 14), start: at(2026, 11, 6, 9), minutes: 30)
        #expect(ids(make(day: at(2026, 11, 5), reminders: [r], elsewhere: []).timed) == ["t"])
        let model = make(day: at(2026, 11, 5), reminders: [r], elsewhere: [block])
        #expect(model.timed.isEmpty)
        #expect(model.tray.isEmpty)
    }
}
