import Foundation

public struct Event: Equatable, Codable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var notes: String?
    public var start: Date
    public var end: Date?
    public var isAllDay: Bool
    public var location: String?
    public var recurrence: RecurrenceRule?
    public var exceptionDates: [Date]
    public var url: String?

    public init(
        id: String = UUID().uuidString,
        title: String,
        notes: String? = nil,
        start: Date,
        end: Date? = nil,
        isAllDay: Bool = false,
        location: String? = nil,
        recurrence: RecurrenceRule? = nil,
        exceptionDates: [Date] = [],
        url: String? = nil
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.recurrence = recurrence
        self.exceptionDates = exceptionDates
        self.url = url
    }

    /// A copy starting at `newStart`, with `end` (if any) shifted by the same delta so the
    /// event's duration is preserved. Every other field is left untouched.
    public func settingStart(_ newStart: Date) -> Event {
        var copy = self
        copy.start = newStart
        if let end {
            copy.end = end.addingTimeInterval(newStart.timeIntervalSince(start))
        }
        return copy
    }

    /// A copy moved to `date` and switched to all-day or timed. An all-day item is stored at the
    /// start of its day. Switching between all-day and timed drops `end` (a timed range makes no
    /// sense as all-day and vice versa); an event that keeps its kind keeps its duration, as
    /// `settingStart(_:)` does. Every other field is left untouched.
    public func rescheduled(to date: Date, allDay: Bool) -> Event {
        var copy = settingStart(FormFields.normalizedStart(date, allDay: allDay))
        if allDay != isAllDay { copy.end = nil }
        copy.isAllDay = allDay
        return copy
    }

    /// A copy scheduled the way the add/edit form describes it: `start` and `end` (nil = no end)
    /// as given (an end not after the start is stored as none). An all-day item is stored at the
    /// start of its day, and its `end` is its last day (inclusive; see `EventSchedule.storedEnd`). Every other field is left untouched.
    public func scheduled(start: Date, end: Date?, allDay: Bool) -> Event {
        var copy = self
        copy.isAllDay = allDay
        if allDay {
            copy.start = FormFields.normalizedStart(start, allDay: true)
        } else {
            copy.start = start
        }
        copy.end = end.flatMap { EventSchedule.storedEnd($0, start: start, allDay: allDay) }
        return copy
    }
}
