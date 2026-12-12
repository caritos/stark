import Testing
import Foundation
@testable import StarkKit

@Suite("Issue 125 test gaps")
struct Issue125GapTests {
    private let today = AppleFixtures.defaultStart

    private func find(_ events: [AppleCalendarEvent], _ query: String) -> [AgendaItem] {
        SearchResults.find(apple: AppleSnapshot(events: events, reminders: []), query: query, today: today)
    }

    @Test("an occurrence starting exactly at `today` is the series' row")
    func searchBoundary() {
        let rows = find([
            AppleFixtures.event("s", title: "Gym", start: today.addingTimeInterval(-86_400)),
            AppleFixtures.event("s", title: "Gym", start: today),
            AppleFixtures.event("s", title: "Gym", start: today.addingTimeInterval(86_400)),
        ], "gym")
        #expect(rows.map(\.occurrence) == [today])
    }

    @Test("a detached occurrence with its own title is found by it")
    func searchDetachedTitle() {
        let later = today.addingTimeInterval(7 * 86_400)
        let events = [
            AppleFixtures.event("s", title: "Gym", start: today),
            AppleFixtures.event("s/RID=123", title: "Gym with Sam", start: later),
        ]
        #expect(find(events, "sam").map(\.occurrence) == [later])
        #expect(find(events, "gym").map(\.occurrence) == [today])
    }

    @Test("Remove This Occurrence: a repeating event, or a repeating reminder with a next date")
    func removeOccurrenceRule() {
        let rows = mergeAppleItems(
            snapshot: AppleSnapshot(events: [AppleFixtures.event("e")],
                                    reminders: [AppleFixtures.task("r", due: today, isRecurring: true)]),
            in: today.addingTimeInterval(-86_400)...today.addingTimeInterval(86_400), today: today)
        let event = rows.first { !$0.appleSource.isReminder }!
        let reminder = rows.first { $0.appleSource.isReminder }!
        #expect(!ItemDeletePrompt.offersRemoveOccurrence(event, details: nil))
        #expect(!ItemDeletePrompt.offersRemoveOccurrence(reminder, details: nil))
        let series = ItemDetails(calendarID: "cal", hasUnrepresentableRepeat: true)
        #expect(ItemDeletePrompt.offersRemoveOccurrence(event, details: series))
        #expect(!ItemDeletePrompt.offersRemoveOccurrence(reminder, details: series))
        let weekly = ItemDetails(reminder: Reminder(id: "r", title: "Bins", dueDate: today,
                                                    recurrence: RecurrenceRule(frequency: .weekly)),
                                 calendarID: "cal")
        #expect(ItemDeletePrompt.offersRemoveOccurrence(reminder, details: weekly, today: today))
    }
}
