import Foundation

public struct RecurrenceRule: Equatable, Codable, Sendable {
    public enum Frequency: String, Codable, Equatable, Sendable {
        case daily, weekly, monthly, yearly
    }

    public var frequency: Frequency
    public var interval: Int
    public var byDay: [Weekday]?
    public var byMonthDay: [Int]?
    public var byPositionalDay: [PositionalDay]?
    public var byMonth: [Month]?
    public var count: Int?
    public var until: Date?

    public init(
        frequency: Frequency,
        interval: Int = 1,
        byDay: [Weekday]? = nil,
        byMonthDay: [Int]? = nil,
        byPositionalDay: [PositionalDay]? = nil,
        byMonth: [Month]? = nil,
        count: Int? = nil,
        until: Date? = nil
    ) {
        self.frequency = frequency
        self.interval = interval
        self.byDay = byDay
        self.byMonthDay = byMonthDay
        self.byPositionalDay = byPositionalDay
        self.byMonth = byMonth
        self.count = count
        self.until = until
    }
}

extension RecurrenceRule {
    /// Repeats every single day: daily, every 1, with no by-day, month-day, positional or month
    /// parts. An end (`count`, `until`) does not change that.
    public var isEveryDay: Bool {
        frequency == .daily && interval == 1 && (byDay ?? []).isEmpty && (byMonthDay ?? []).isEmpty
            && (byPositionalDay ?? []).isEmpty && (byMonth ?? []).isEmpty
    }
}
