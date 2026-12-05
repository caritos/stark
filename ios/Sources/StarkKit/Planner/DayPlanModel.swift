// ios/Sources/StarkKit/Planner/DayPlanModel.swift
import Foundation

/// What the day planner shows for one day: the tray of open tasks still to place, the tasks
/// already on the timeline at their own due time, that day's events, and the saved plan blocks
/// that still refer to an open task. Read-only: building it never changes a reminder or a plan.
public struct DayPlanModel {
    public let day: Date
    /// Open reminder rows not planned on `day` and not already timed on it: overdue first (by
    /// missed occurrence), then by occurrence. Overdue rows from `mergeAppleItems` have
    /// `displayDate` pinned to start-of-today; reminders due outside the load range (far future,
    /// or before a far-ahead day's range) keep their own due date as `displayDate`.
    public let tray: [AgendaItem]
    /// The tray split by each item's own `occurrence` (its missed date for an overdue row, never
    /// the pinned display date) against `day`, by calendar day: before `day`, newest first.
    public let trayPast: [AgendaItem]
    /// Tray items whose occurrence is on `day`, by occurrence then title.
    public let trayToday: [AgendaItem]
    /// Tray items whose occurrence is after `day`, soonest first.
    public let trayFuture: [AgendaItem]
    /// Open undated Apple reminders not planned (on `day` or elsewhere), by title: the tray's
    /// "No date" pane (`TrayPane.noDate`). Never part of `tray`. Empty for a lapsed day and when
    /// there are no undated Apple reminders.
    public let trayNoDate: [AgendaItem]
    /// Open reminder rows due on `day` at a set time (not overdue, not 00:00) with no block.
    public let timed: [AgendaItem]
    /// Event rows on `day` that are all-day or multi-day (`isBannerEvent`), one per event, shown
    /// in a banner above the timeline.
    public let allDayEvents: [AgendaItem]
    /// Single-day timed event rows on `day` (shown on the timeline).
    public let events: [AgendaItem]
    /// Plans starting on `day` whose reminder occurrence is still open. Others (task gone, done
    /// or moved to another due day, lapsed day) are left out here, not deleted from the sidecar.
    public let blocks: [PlanBlock]
    /// Plans starting on `day` whose task has been completed, by start: they stay on the
    /// timeline as read-only DONE blocks (`appleDoneBlock`). Empty for a lapsed day.
    public let doneBlocks: [DoneBlock]
    public var doneCount: Int { doneBlocks.count }

    /// A plan block whose task is done, with the task's title.
    public struct DoneBlock: Equatable, Identifiable, Sendable {
        public let block: PlanBlock
        public let title: String
        public var id: String { block.id }
        public init(block: PlanBlock, title: String) {
            self.block = block
            self.title = title
        }
    }

    /// The planner header's count line, e.g. "3 DONE - 2 PLANNED" (a 0 part is left out);
    /// nil when nothing is done.
    public static func summary(done: Int, planned: Int) -> String? {
        guard done > 0 else { return nil }
        return planned > 0 ? "\(done) DONE - \(planned) PLANNED" : "\(done) DONE"
    }

    init(day: Date, tray: [AgendaItem], timed: [AgendaItem], allDayEvents: [AgendaItem],
         events: [AgendaItem], blocks: [PlanBlock], doneBlocks: [DoneBlock] = [],
         trayNoDate: [AgendaItem] = [],
         calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.day = day
        self.trayNoDate = trayNoDate
        self.doneBlocks = doneBlocks
        self.tray = tray
        self.timed = timed
        self.allDayEvents = allDayEvents
        self.events = events
        self.blocks = blocks
        let dayStart = calendar.startOfDay(for: day)
        func occurrenceDay(_ item: AgendaItem) -> Date { calendar.startOfDay(for: item.occurrence) }
        func ascending(_ lhs: AgendaItem, _ rhs: AgendaItem) -> Bool {
            (lhs.occurrence, lhs.title, lhs.id) < (rhs.occurrence, rhs.title, rhs.id)
        }
        trayPast = tray.filter { occurrenceDay($0) < dayStart }.sorted {
            ($1.occurrence, $0.title, $0.id) < ($0.occurrence, $1.title, $1.id)
        }
        trayToday = tray.filter { occurrenceDay($0) == dayStart }.sorted(by: ascending)
        trayFuture = tray.filter { occurrenceDay($0) > dayStart }.sorted(by: ascending)
    }

    /// Everything comes from `apple` (the overlay's snapshot, already filtered by the
    /// calendar/list selection) and `plans` (the sidecar's blocks, reminderID `apple-<identifier>`;
    /// the planner passes the viewed day's draft blocks instead of its saved ones while editing).
    /// - Events and dated reminders join through `mergeAppleItems` over
    ///   `AgendaWindow.loadRange(around: day)` (ids `apple-<identifier>`), plus every open dated
    ///   reminder outside that range (far past or far future), with its own due date as
    ///   `displayDate`. An Apple reminder is Apple's single open occurrence, so a repeating one
    ///   due later is in `trayFuture` like any other.
    /// - Open undated reminders go to `trayNoDate` (`undatedAppleReminders`), never to `tray`.
    /// - Plans match rows by reminder id + occurrence day.
    /// - `plannedElsewhere` blocks (starting on another day, not before `today`'s day) hide the
    ///   open row they match from the tray and the timeline.
    /// - A `day` before `today`'s day has lapsed: no tray, timed tasks or blocks.
    /// - Done blocks follow `appleDoneBlock(for:apple:calendar:)`.
    public static func make(
        day: Date, today: Date, plans: [PlanBlock],
        plannedElsewhere: [PlanBlock] = [],
        apple: AppleSnapshot,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> DayPlanModel {
        let plans = uniqueByID(plans)
        let dayStart = calendar.startOfDay(for: day)
        let range = AgendaWindow.loadRange(around: day, calendar: calendar)
        let built = mergeAppleItems(snapshot: apple, in: range, today: today, calendar: calendar)

        func isOnDay(_ date: Date) -> Bool { calendar.isDate(date, inSameDayAs: dayStart) }

        let eventItems = built.filter {
            if case .event = $0.kind { return isOnDay($0.displayDate) } else { return false }
        }
        var bannerSeen = Set<String>()
        let allDayEvents = eventItems.filter { item in
            guard case .event(let e) = item.kind, isBannerEvent(e, calendar: calendar) else { return false }
            return bannerSeen.insert(e.id).inserted
        }
        var timelineSeen = Set<String>()
        let timedEvents = eventItems.filter { item in
            guard case .event(let e) = item.kind, !isBannerEvent(e, calendar: calendar) else { return false }
            return timelineSeen.insert(item.id).inserted
        }

        guard dayStart >= calendar.startOfDay(for: today) else {
            return DayPlanModel(day: day, tray: [], timed: [], allDayEvents: allDayEvents, events: timedEvents, blocks: [], calendar: calendar)
        }

        // Every open reminder row (the merge's, plus dated ones outside its range).
        var open = built.filter { item in
            guard case .reminder(let r) = item.kind else { return false }
            return !r.isCompleted
        }
        let listed = Set(open.compactMap { item -> String? in
            if case .reminder(let r) = item.kind { return r.id } else { return nil }
        })
        let todayStart = calendar.startOfDay(for: today)
        for a in apple.reminders where !a.isCompleted && a.due != nil {
            let (r, source) = appleReminderValue(a, calendar: calendar)
            guard !listed.contains(r.id), let due = r.dueDate, !range.contains(due) else { continue }
            open.append(AgendaItem(kind: .reminder(r), occurrence: due, displayDate: due,
                                   isOverdue: calendar.startOfDay(for: due) < todayStart, appleSource: source))
        }
        let undated = undatedAppleReminders(apple, calendar: calendar)

        func reminderID(_ item: AgendaItem) -> String? {
            if case .reminder(let r) = item.kind { return r.id } else { return nil }
        }
        func matches(_ plan: PlanBlock, _ item: AgendaItem) -> Bool {
            reminderID(item) == plan.reminderID && calendar.isDate(item.occurrence, inSameDayAs: plan.occurrence)
        }

        let blocks = plans
            .filter { plan in isOnDay(plan.start) && (open + undated).contains { matches(plan, $0) } }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        // A task planned on another (not lapsed) day belongs to that day, not to this tray.
        let elsewhere = plannedElsewhere.filter {
            !isOnDay($0.start) && calendar.startOfDay(for: $0.start) >= todayStart
        }
        func isUnplanned(_ item: AgendaItem) -> Bool {
            !blocks.contains { matches($0, item) } && !elsewhere.contains { matches($0, item) }
        }
        let unplanned = open.filter(isUnplanned)
        let trayNoDate = undated.filter(isUnplanned)

        let timed = unplanned
            .filter { !$0.isOverdue && isOnDay($0.displayDate) && calendar.startOfDay(for: $0.displayDate) != $0.displayDate }
            .sorted { ($0.displayDate, $0.id) < ($1.displayDate, $1.id) }
        let timedIDs = Set(timed.map(\.id))
        let tray = unplanned
            .filter { !timedIDs.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.isOverdue != rhs.isOverdue { return lhs.isOverdue }
                return (lhs.occurrence, lhs.id) < (rhs.occurrence, rhs.id)
            }

        // Completed tasks' plans on this day (never one already shown as an open block).
        let blockIDs = Set(blocks.map(\.id))
        let doneBlocks = plans
            .filter { isOnDay($0.start) && !blockIDs.contains($0.id) }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
            .compactMap { plan -> DoneBlock? in
                appleDoneBlock(for: plan, apple: apple, calendar: calendar)
            }

        return DayPlanModel(day: day, tray: tray, timed: timed, allDayEvents: allDayEvents,
                            events: timedEvents, blocks: blocks, doneBlocks: doneBlocks, trayNoDate: trayNoDate,
                            calendar: calendar)
    }

    /// Each block id once, the first occurrence winning, order kept: a plans list holding one
    /// block twice counts it once (in the planner and in `DayHistory`).
    static func uniqueByID(_ plans: [PlanBlock]) -> [PlanBlock] {
        var seen = Set<String>()
        return plans.filter { seen.insert($0.id).inserted }
    }

    /// The Apple reminder this plan refers to (`apple-<identifier>`), or nil (not an Apple id, or
    /// the reminder is not in the snapshot).
    static func appleReminder(for plan: PlanBlock, in apple: AppleSnapshot) -> AppleReminder? {
        guard plan.reminderID.hasPrefix(ItemOrigin.applePrefix) else { return nil }
        let identifier = String(plan.reminderID.dropFirst(ItemOrigin.applePrefix.count))
        return apple.reminders.first { $0.id == identifier }
    }

    /// An Apple plan reads DONE (spec Decision 1, spike (a)) when, in order:
    /// 1. the reminder itself is completed (a one-off, or a series that ended);
    /// rules 2 and 3 only for a REPEATING reminder (`AppleReminder.isRecurring`; a one-off is
    /// otherwise open, MISSED on a past day, and has no block when its due day moved):
    /// 2. a completed copy exists for that occurrence: another completed reminder in the same list
    ///    with the same title, due on the plan's occurrence day (Apple leaves one per completion of
    ///    a repeating reminder, with a new identifier and the old due date): positive evidence;
    /// 3. the series has moved past it: the reminder's current due day is after the plan's
    ///    occurrence day (the fallback when the copy is outside the fetched snapshot).
    /// nil otherwise (still open, or the reminder is gone).
    static func appleDoneBlock(for plan: PlanBlock, apple: AppleSnapshot, calendar: Calendar) -> DoneBlock? {
        guard let master = appleReminder(for: plan, in: apple) else { return nil }
        let done = DoneBlock(block: plan, title: master.title)
        if master.isCompleted { return done }
        // A one-off has no other occurrences: a later due date means it was moved, and a
        // same-title completed reminder is another item. Rules 2 and 3 are for repeating ones.
        guard master.isRecurring else { return nil }
        let hasCopy = apple.reminders.contains { copy in
            guard copy.isCompleted, copy.id != master.id, copy.title == master.title,
                  copy.calendar.id == master.calendar.id, let due = copy.due else { return false }
            return calendar.isDate(due, inSameDayAs: plan.occurrence)
        }
        if hasCopy { return done }
        if let due = master.due, calendar.startOfDay(for: due) > calendar.startOfDay(for: plan.occurrence) {
            return done
        }
        return nil
    }

    /// Banner, not timeline: an all-day event, or a multi-day one, i.e. its end falls on a later
    /// calendar day than its start (`spanDays`, the agenda's own span rule). An end at exactly
    /// 00:00 of the day after the start does not count: 22:00-24:00 is a single-day event.
    static func isBannerEvent(_ event: Event, calendar: Calendar) -> Bool {
        if event.isAllDay { return true }
        let span = spanDays(of: event, calendar: calendar)
        guard span == 1, let end = event.end else { return span > 1 }
        return end != calendar.startOfDay(for: end)
    }
}
