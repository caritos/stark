import Foundation

/// What an event row's time line says for the day it sits on.
public enum EventRowSpan: Equatable, Sendable {
    /// The row's time of day, to the event's real end (nil when it has none).
    case from(Date, to: Date?)
    /// A later day on which only the end is left to say.
    case until(Date)
}

extension AgendaItem {
    /// Nil for reminders. An Apple event row's `end` is already its own occurrence's end (EventKit
    /// expands series), so it is never shifted onto the row's day.
    public func eventRowSpan(calendar: Calendar = Calendar(identifier: .gregorian)) -> EventRowSpan? {
        guard case .event(let event) = kind else { return nil }
        if let end = event.end, occurrence > event.start,
           !calendar.isDate(event.start, inSameDayAs: occurrence),
           calendar.isDate(occurrence, inSameDayAs: end) || occurrence >= end {
            return .until(end)
        }
        return .from(occurrence, to: event.end)
    }
}
