// ios/Sources/StarkKit/Planner/AgendaBuilder.swift
import Foundation

/// One row of the agenda: a dated occurrence of an event or reminder.
public struct AgendaItem: Identifiable, Equatable {
    public enum Kind: Equatable {
        case event(Event)
        case reminder(Reminder)
    }

    public let kind: Kind
    /// The real scheduled occurrence. This is what Done / Skip / Undo act on.
    public let occurrence: Date
    /// Where the row sits in the list. Equal to `occurrence` unless the row is overdue-pinned.
    public let displayDate: Date
    /// True when `occurrence` is a missed date and the row stands for it. A normal overdue row has
    /// `displayDate` at start-of-today; a planned copy of an overdue row (`plan != nil`) keeps
    /// `isOverdue == true` but its `displayDate` is `plan.start`, which can be a later day.
    public let isOverdue: Bool
    /// Timeboxing: the plan block this row was placed by (`applyPlans`), or nil for a normal row.
    /// A planned row's `displayDate` is the plan's start.
    public let plan: PlanBlock?

    /// Set only on Apple Calendar / Reminders rows (editable through `ItemRouter` unless their
    /// calendar is not writable or the event is invitee-only); nil for Stark's own rows.
    /// Not part of `id`.
    public let appleSource: AppleSource?

    public init(kind: Kind, occurrence: Date, displayDate: Date, isOverdue: Bool, plan: PlanBlock? = nil,
                appleSource: AppleSource? = nil) {
        self.kind = kind
        self.occurrence = occurrence
        self.displayDate = displayDate
        self.isOverdue = isOverdue
        self.plan = plan
        self.appleSource = appleSource
    }

    /// Stable row id. A planned copy appends `-plan-<plan id>`, so it never collides with the
    /// unplanned row it was copied from (both can be listed, on different days).
    public var id: String {
        let base: String
        switch kind {
        case .event(let event): base = "\(event.id)-\(occurrence.timeIntervalSince1970)"
        case .reminder(let reminder): base = "\(reminder.id)-\(occurrence.timeIntervalSince1970)"
        }
        guard let plan else { return base }
        return "\(base)-plan-\(plan.id)"
    }

    /// The planned time range (`plan.start...plan.end`), or nil for an unplanned row.
    public var plannedRange: ClosedRange<Date>? {
        plan.map { $0.start...$0.end }
    }

    public var title: String {
        switch kind {
        case .event(let event): return event.title
        case .reminder(let reminder): return reminder.title
        }
    }

    /// Reminders only; events are never completed.
    public var isCompleted: Bool {
        switch kind {
        case .event: return false
        case .reminder(let reminder): return reminder.isCompleted
        }
    }

    public var isRecurring: Bool {
        switch kind {
        case .event(let event): return event.recurrence != nil
        case .reminder(let reminder): return reminder.recurrence != nil
        }
    }

    /// The row draws the repeat glyph: a row carrying a stored repeat rule (`withStoredItem`), or a
    /// repeating Apple reminder (whose synthetic `Reminder` has no recurrence; the flag is on
    /// `appleSource`).
    public var showsRepeatGlyph: Bool { isRecurring || appleSource?.isRecurringSeries == true }

    /// Reminders only: the priority level shown as `!` marks on the row. `.none` for events and
    /// for reminders without a priority.
    public var priority: ReminderPriority {
        guard case .reminder(let reminder) = kind else { return .none }
        return ReminderPriority(icalValue: reminder.priority)
    }
}

/// The agenda's one ordering, shared by `mergeAppleItems` and `applyPlans`: by day of
/// `displayDate`; within a day overdue rows (by missed `occurrence`), then normal incomplete/event
/// rows (by `displayDate`), then completed rows; ties break on `id`. A planned row (`plan != nil`)
/// always sorts as a normal incomplete row at its planned time, even when it carries an overdue miss.
func sortAgendaItems(_ items: [AgendaItem], calendar: Calendar) -> [AgendaItem] {
    // Decorate, sort, undecorate: each item's sort key (day, group, key, id) is computed once, not
    // on every comparison (`startOfDay` and `id` are far too costly to repeat n log n times).
    let decorated = items.map { item in
        SortKey(
            dayStart: calendar.startOfDay(for: item.displayDate),
            group: sortGroup(item),
            // Overdue rows all share a displayDate, so their real order is the missed occurrence.
            key: item.isOverdue && item.plan == nil ? item.occurrence : item.displayDate,
            id: item.id,
            item: item
        )
    }
    return decorated.sorted { lhs, rhs in
        if lhs.dayStart != rhs.dayStart { return lhs.dayStart < rhs.dayStart }
        if lhs.group != rhs.group { return lhs.group < rhs.group }
        if lhs.key != rhs.key { return lhs.key < rhs.key }
        return lhs.id < rhs.id
    }.map(\.item)
}

/// How many days after its start day an event's occurrence runs (0 = a single day). Capped so a
/// bad end date cannot explode the row count.
func spanDays(of event: Event, calendar: Calendar) -> Int {
    guard let end = event.end else { return 0 }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: event.start),
                                       to: calendar.startOfDay(for: end)).day ?? 0
    return min(max(days, 0), 366)
}

/// An agenda item with its sort key precomputed (see `sortAgendaItems`).
private struct SortKey {
    let dayStart: Date
    let group: Int
    let key: Date
    let id: String
    let item: AgendaItem
}

/// 0 = overdue, 1 = normal incomplete/event, 2 = completed. A planned row is never in the overdue
/// group.
private func sortGroup(_ item: AgendaItem) -> Int {
    if item.isOverdue && item.plan == nil { return 0 }
    if item.isCompleted { return 2 }
    return 1
}
