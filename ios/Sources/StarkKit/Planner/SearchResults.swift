// ios/Sources/StarkKit/Planner/SearchResults.swift
import Foundation

/// Text search over the Apple events and reminders in a snapshot — see `SearchView` in the app
/// layer, which is a thin wrapper around this.
///
/// One unconditional case-insensitive substring match across title, notes, and location
/// (events) or title and notes (reminders) — no field picker (a Fantastical-style
/// Title/Notes/Location/All row was considered and dropped for simplicity, see
/// `docs/superpowers/specs/2026-09-23-native-search-design.md`).
///
/// A repeating event is one row, dated by a real occurrence (see `representativeAppleEvents`),
/// because `EditItemView`'s actions write to whatever occurrence date the `AgendaItem` they were
/// opened from carries.
public enum SearchResults {
    /// One row per reminder and one per EVENT SERIES (`representativeAppleEvents`, the nearest
    /// occurrence at or after `today`, else the latest), dated by the item's own date (a date-only
    /// reminder at local midnight, an undated reminder at `.distantPast`, so it sorts to the very
    /// end and its row id stays stable), with the same ids and `AppleSource` as the agenda
    /// (`appleReminderValue`). The engine applies NO window of its own: every event and reminder in
    /// `apple` is searched, completed and undated reminders included. The caller passes a snapshot
    /// of events within two years either side of today and ALL reminders (spec Decision 10), not
    /// the agenda's display snapshot.
    public static func find(apple: AppleSnapshot, query: String, today: Date = Date()) -> [AgendaItem] {
        guard !query.isEmpty else { return [] }
        var results: [AgendaItem] = []

        let calendar = Calendar(identifier: .gregorian)
        // Match first, then collapse each series to one row (a detached occurrence with its own
        // title still counts on its own match).
        let matching = apple.events.filter {
            contains($0.title, query) || contains($0.notes, query) || contains($0.location, query)
        }
        for item in representativeAppleEvents(matching, today: today) {
            let event = Event(id: "apple-\(item.id)", title: item.title, notes: item.notes, start: item.start, end: item.end,
                              isAllDay: item.isAllDay, location: item.location, url: item.url)
            let source = appleEventSource(item, birthYears: apple.birthYears)
            results.append(AgendaItem(kind: .event(event), occurrence: item.start, displayDate: item.start, isOverdue: false, appleSource: source))
        }
        for item in apple.reminders where contains(item.title, query) || contains(item.notes, query) {
            let (reminder, source) = appleReminderValue(item, calendar: calendar)
            let date = reminder.dueDate ?? .distantPast
            results.append(AgendaItem(kind: .reminder(reminder), occurrence: date, displayDate: date, isOverdue: false, appleSource: source))
        }

        // Newest date first (issue raised as "sort by most recent created" -- there is no
        // creation timestamp in the model, so this sorts by each item's own date instead,
        // descending).
        return results.sorted { $0.displayDate > $1.displayDate }
    }

    /// One Apple event per series: occurrences sharing an
    /// identifier (a detached one adds `/RID=<n>` to it) collapse to the soonest at or after
    /// `today`, else the latest. The caller passes only the matching occurrences.
    static func representativeAppleEvents(_ events: [AppleCalendarEvent], today: Date) -> [AppleCalendarEvent] {
        var bySeries: [String: [AppleCalendarEvent]] = [:]
        var order: [String] = []
        for event in events {
            let series = event.id.range(of: "/RID=").map { String(event.id[..<$0.lowerBound]) } ?? event.id
            if bySeries[series] == nil { order.append(series) }
            bySeries[series, default: []].append(event)
        }
        return order.compactMap { series in
            let occurrences = bySeries[series] ?? []
            return occurrences.filter { $0.start >= today }.min { $0.start < $1.start }
                ?? occurrences.max { $0.start < $1.start }
        }
    }

    /// `.range(of:options:)` avoids allocating a lowercased copy of every field on every call
    /// (this runs once per keystroke over the user's whole history -- a real dataset in this
    /// project has run to 8,000+ lines/items).
    private static func contains(_ haystack: String?, _ query: String) -> Bool {
        guard let haystack, !query.isEmpty else { return false }
        return haystack.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
