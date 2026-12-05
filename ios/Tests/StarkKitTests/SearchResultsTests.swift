// ios/Tests/StarkKitTests/SearchResultsTests.swift
import Testing
import Foundation
@testable import StarkKit

struct SearchResultsTests {
    private func find(events: [AppleCalendarEvent] = [], reminders: [AppleReminder] = [], query: String,
                      today: Date) -> [AgendaItem] {
        SearchResults.find(apple: AppleFixtures.snapshot(events: events, reminders: reminders),
                           query: query, today: today)
    }

    private func event(_ title: String, notes: String? = nil, location: String? = nil, day: String) -> AppleCalendarEvent {
        AppleFixtures.event(title: title, notes: notes, location: location, start: DateMath.date(from: day))
    }

    private func reminder(_ title: String, notes: String? = nil, day: String?) -> AppleReminder {
        AppleFixtures.reminder(title: title, notes: notes, due: day.map { DateMath.date(from: $0) }, dueHasTime: false)
    }

    @Test("matches title, notes, and location for events; title and notes for reminders")
    func matchesRelevantFields() {
        let today = DateMath.date(from: "2026-09-23")
        let events = [
            event("Team Standup", day: "2026-09-24"),
            event("Unrelated", notes: "mentions standup in notes", day: "2026-09-25"),
            event("Also unrelated", location: "Standup Room", day: "2026-09-26"),
            event("Nothing matches here", day: "2026-09-27"),
        ]
        let reminders = [
            reminder("Standup notes", day: "2026-09-24"),
            reminder("Something else", notes: "standup follow-up", day: "2026-09-25"),
            reminder("No match", day: "2026-09-26"),
        ]

        let results = find(events: events, reminders: reminders, query: "standup", today: today)

        #expect(results.count == 5)
    }

    @Test("case-insensitive")
    func caseInsensitive() {
        let today = DateMath.date(from: "2026-09-23")
        let results = find(events: [event("BIRTHDAY PARTY", day: "2026-09-23")], query: "birthday", today: today)
        #expect(results.count == 1)
    }

    @Test("empty query returns no results")
    func emptyQueryReturnsNothing() {
        let today = DateMath.date(from: "2026-09-23")
        #expect(find(events: [event("Anything", day: "2026-09-23")], query: "", today: today).isEmpty)
    }

    @Test("a reminder with no due date is not lost -- sorts to the very end, not 'now'")
    func undatedReminderSortsLast() {
        let today = DateMath.date(from: "2026-09-23")
        let dated = reminder("Dated Match", day: "2026-09-23")
        let undated = reminder("Undated Match", day: nil)

        let results = find(reminders: [dated, undated], query: "match", today: today)

        #expect(results.count == 2)
        #expect(results[0].title == "Dated Match")
        #expect(results[1].title == "Undated Match")
    }

    @Test("results are sorted newest date first")
    func sortedByDateDescending() {
        let today = DateMath.date(from: "2026-09-23")
        let events = [
            event("Match Earlier", day: "2026-09-24"),
            event("Match Later", day: "2026-10-01"),
        ]
        let results = find(events: events, query: "match", today: today)
        #expect(results.map(\.title) == ["Match Later", "Match Earlier"])
    }
}
