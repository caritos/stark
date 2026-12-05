import Testing
import Foundation
@testable import StarkKit

struct PlanDraftTests {
    let cal = Calendar(identifier: .gregorian)

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    var today: Date { at(2026, 11, 2, 10) }
    var day: Date { at(2026, 11, 3) }

    func model(reminders: [AppleReminder], events: [AppleCalendarEvent] = [], plans: [PlanBlock] = []) -> DayPlanModel {
        DayPlanModel.make(day: day, events: [], reminders: [], plans: plans, today: today,
                          apple: AppleFixtures.snapshot(events: events, reminders: reminders))
    }
    func item(_ model: DayPlanModel, _ id: String) -> AgendaItem {
        (model.tray + model.timed).first {
            if case .reminder(let r) = $0.kind { return r.id == "apple-\(id)" } else { return false }
        }!
    }

    @Test func placeUsesDefaultThirty() {
        let r = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let m = model(reminders: [r])
        var draft = PlanDraft(model: m)
        let ok1 = draft.place(item(m, "a"), at: at(2026, 11, 3, 9, 7))
        #expect(ok1)
        #expect(draft.blocks.count == 1)
        #expect(draft.blocks[0].minutes == 30)
        #expect(draft.blocks[0].start == at(2026, 11, 3, 9))
        #expect(draft.blocks[0].reminderID == "apple-a")
        #expect(draft.blocks[0].occurrence == at(2026, 10, 30, 9))
    }

    @Test func placeEventIsRefused() {
        let e = AppleFixtures.event("e", title: "Meet", start: at(2026, 11, 3, 13), end: at(2026, 11, 3, 14))
        let m = model(reminders: [], events: [e])
        var draft = PlanDraft(model: m)
        let ok2 = draft.place(m.events[0], at: at(2026, 11, 3, 9))
        #expect(ok2 == false)
        #expect(draft.blocks.isEmpty)
    }

    @Test func movingTimedTaskCreatesBlockAndLeavesReminder() {
        let r = AppleFixtures.task("t", "T", due: at(2026, 11, 3, 15))
        let before = r
        let m = model(reminders: [r])
        var draft = PlanDraft(model: m)
        let ok3 = draft.place(m.timed[0], at: at(2026, 11, 3, 10))
        #expect(ok3)
        #expect(draft.blocks.count == 1)
        #expect(draft.blocks[0].start == at(2026, 11, 3, 10))
        #expect(r == before)
        #expect(r.due == at(2026, 11, 3, 15))
    }

    @Test func placingAlreadyPlacedItemMovesIt() {
        let r = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let m = model(reminders: [r])
        var draft = PlanDraft(model: m)
        _ = draft.place(item(m, "a"), at: at(2026, 11, 3, 9))
        let ok4 = draft.place(item(m, "a"), at: at(2026, 11, 3, 11))
        #expect(ok4)
        #expect(draft.blocks.count == 1)
        #expect(draft.blocks[0].start == at(2026, 11, 3, 11))
    }

    @Test func removeReturnsToTray() {
        let r = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let m0 = model(reminders: [r])
        var draft = PlanDraft(model: m0)
        _ = draft.place(item(m0, "a"), at: at(2026, 11, 3, 9))
        let planned = model(reminders: [r], plans: draft.blocks)
        #expect(planned.tray.isEmpty)
        draft.remove(id: draft.blocks[0].id)
        #expect(draft.blocks.isEmpty)
        let after = model(reminders: [r], plans: draft.blocks)
        #expect(after.tray.count == 1)
    }

    @Test func hasChangesFalseUntilEdited() {
        let r = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let block = PlanBlock(id: "b", reminderID: "apple-a", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 9), minutes: 30)
        let m = model(reminders: [r], plans: [block])
        var draft = PlanDraft(model: m)
        #expect(draft.hasChanges == false)
        let ok5 = draft.move(id: "b", to: at(2026, 11, 3, 11))
        #expect(ok5)
        #expect(draft.hasChanges)
        let ok6 = draft.move(id: "b", to: at(2026, 11, 3, 9))
        #expect(ok6)
        #expect(draft.hasChanges == false)
        draft.resize(id: "b", toMinutes: 60)
        #expect(draft.hasChanges)
    }

    @Test func overlappingMoveIsShiftedToFreeSlot() {
        let r1 = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let r2 = AppleFixtures.task("c", "C", due: at(2026, 10, 30, 9))
        let b1 = PlanBlock(id: "b1", reminderID: "apple-a", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 9), minutes: 60)
        let b2 = PlanBlock(id: "b2", reminderID: "apple-c", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 12), minutes: 30)
        let m = model(reminders: [r1, r2], plans: [b1, b2])
        var draft = PlanDraft(model: m)
        let ok7 = draft.move(id: "b2", to: at(2026, 11, 3, 9, 15))
        #expect(ok7)
        let moved = draft.blocks.first { $0.id == "b2" }!
        let other = draft.blocks.first { $0.id == "b1" }!
        #expect(!(moved.start < other.end && other.start < moved.end))
        #expect(moved.start == at(2026, 11, 3, 8, 30))
        let ok8 = draft.move(id: "nope", to: at(2026, 11, 3, 9))
        #expect(ok8 == false)
    }

    @Test func resizeRespectsNeighbour() {
        let r1 = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let r2 = AppleFixtures.task("c", "C", due: at(2026, 10, 30, 9))
        let b1 = PlanBlock(id: "b1", reminderID: "apple-a", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 9), minutes: 30)
        let b2 = PlanBlock(id: "b2", reminderID: "apple-c", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 10), minutes: 30)
        let m = model(reminders: [r1, r2], plans: [b1, b2])
        var draft = PlanDraft(model: m)
        draft.resize(id: "b1", toMinutes: 180)
        #expect(draft.blocks.first { $0.id == "b1" }!.minutes == 60)
        draft.resize(id: "zzz", toMinutes: 15)
        #expect(draft.blocks.count == 2)
    }

    // MARK: Retained entries (saved blocks the model does not show)

    @Test func completedAndUnknownTaskBlocksAreRetainedOnSave() {
        let open = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        let done = AppleFixtures.task("d", "D", due: at(2026, 11, 3, 8), done: true)
        let visible = PlanBlock(id: "v", reminderID: "apple-a", occurrence: at(2026, 10, 30, 9), start: at(2026, 11, 3, 9), minutes: 30)
        let completed = PlanBlock(id: "c", reminderID: "apple-d", occurrence: at(2026, 11, 3, 8), start: at(2026, 11, 3, 13), minutes: 30)
        let unloaded = PlanBlock(id: "u", reminderID: "apple-elsewhere", occurrence: at(2027, 2, 1, 9), start: at(2026, 11, 3, 15), minutes: 60)
        let saved = [visible, completed, unloaded]
        let m = model(reminders: [open, done], plans: saved)
        #expect(m.blocks.map(\.id) == ["v"])
        var draft = PlanDraft(model: m, saved: saved)
        #expect(draft.blocks.map(\.id) == ["v"])
        #expect(draft.hasChanges == false)
        #expect(Set(draft.blocksToSave.map(\.id)) == ["v", "c", "u"])
        // Removing the visible block removes it, the retained ones stay.
        draft.remove(id: "v")
        #expect(draft.hasChanges)
        #expect(Set(draft.blocksToSave.map(\.id)) == ["c", "u"])
    }

    @Test func retainedBlocksDoNotBlockPlacement() {
        let open = AppleFixtures.task("a", "A", due: at(2026, 10, 30, 9))
        // A retained block for an unloaded task sits at 09:00-10:00.
        let unloaded = PlanBlock(id: "u", reminderID: "apple-elsewhere", occurrence: at(2027, 2, 1, 9), start: at(2026, 11, 3, 9), minutes: 60)
        let m = model(reminders: [open], plans: [unloaded])
        var draft = PlanDraft(model: m, saved: [unloaded])
        let ok = draft.place(item(m, "a"), at: at(2026, 11, 3, 9))
        #expect(ok)
        #expect(draft.blocks.first { $0.reminderID == "apple-a" }?.start == at(2026, 11, 3, 9))
        #expect(draft.blocksToSave.count == 2)
    }

    @Test func savedBlocksOnOtherDaysAreNotRetained() {
        let other = PlanBlock(id: "o", reminderID: "apple-x", occurrence: at(2026, 11, 4, 9), start: at(2026, 11, 4, 9), minutes: 30)
        let m = model(reminders: [])
        let draft = PlanDraft(model: m, saved: [other])
        #expect(draft.blocksToSave.isEmpty)
    }
}

// MARK: Done blocks (read-only obstacles)

struct PlanDraftDoneBlockTests {
    let cal = Calendar(identifier: .gregorian)

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    var today: Date { at(2026, 11, 2, 10) }
    var day: Date { at(2026, 11, 2) }

    let open = AppleFixtures.task("a", "A", due: Calendar(identifier: .gregorian)
        .date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 9))!)
    var done: AppleReminder {
        AppleFixtures.task("d", "Done", due: at(2026, 11, 2), done: true)
    }
    /// The done block sits at 09:00-10:00.
    var doneBlock: PlanBlock {
        PlanBlock(id: "done", reminderID: "apple-d", occurrence: at(2026, 11, 2), start: at(2026, 11, 2, 9), minutes: 60)
    }

    func model(plans: [PlanBlock]) -> DayPlanModel {
        DayPlanModel.make(day: day, events: [], reminders: [], plans: plans, today: today,
                          apple: AppleFixtures.snapshot(reminders: [open, done]))
    }
    func item(_ model: DayPlanModel) -> AgendaItem { model.tray.first { $0.title == "A" }! }

    @Test func doneBlockIsReadOnlyAndKeptOnSave() {
        let m = model(plans: [doneBlock])
        var draft = PlanDraft(model: m, saved: [doneBlock])
        #expect(draft.blocks.isEmpty)
        #expect(draft.done.map(\.id) == ["done"])
        #expect(draft.hasChanges == false)
        let movedDone = draft.move(id: "done", to: at(2026, 11, 2, 14))
        #expect(movedDone == false)
        draft.resize(id: "done", toMinutes: 15)
        draft.remove(id: "done")
        #expect(draft.hasChanges == false)
        #expect(draft.blocksToSave == [doneBlock])
        // Kept even when the caller did not pass the saved entries.
        #expect(PlanDraft(model: m).blocksToSave == [doneBlock])
    }

    @Test func doneBlockBlocksPlacement() {
        let m = model(plans: [doneBlock])
        var draft = PlanDraft(model: m, saved: [doneBlock])
        // Dropped at 09:15 over the done block: shifted to the nearest free slot (08:30).
        let ok1 = draft.place(item(m), at: at(2026, 11, 2, 9, 15))
        #expect(ok1)
        let placed = draft.blocks[0]
        #expect(placed.start == at(2026, 11, 2, 8, 30))
        // Moving onto it is shifted too (10:00 is nearer to 09:45 than 08:30 is).
        let ok2 = draft.move(id: placed.id, to: at(2026, 11, 2, 9, 45))
        #expect(ok2)
        #expect(draft.blocks[0].start == at(2026, 11, 2, 10))
        // Growing an 08:00 block stops at the done block's start.
        let ok3 = draft.move(id: placed.id, to: at(2026, 11, 2, 8))
        #expect(ok3)
        draft.resize(id: placed.id, toMinutes: 180)
        #expect(draft.blocks[0].minutes == 60)
        #expect(Set(draft.blocksToSave.map(\.id)) == ["done", placed.id])
    }
}
