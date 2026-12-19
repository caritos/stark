// ios/Sources/StarkKit/Items/ReminderCompletion.swift
import Foundation

/// Completing failed and the due date, already moved to today, could not be put back: the reminder
/// changed, so what shows it has to reload. `underlying` is why completing failed.
struct DueDateLeftMoved: Error {
    let underlying: Error
}

/// Runs completions of one reminder one after another (#131): the checkbox timer, the planner's
/// Done and the Watch can fire at the same moment, and two that both read the old due date would
/// each move it to today and complete it, leaving an extra completed copy.
private actor CompletionGate {
    static let shared = CompletionGate()
    private var tails: [String: Task<Void, Never>] = [:]

    func run(_ key: String, _ body: @escaping @Sendable () async throws -> Void) async throws {
        let previous = tails[key]
        let work = Task<Void, Error> {
            await previous?.value
            try await body()
        }
        let tail = Task<Void, Never> { _ = await work.result }
        tails[key] = tail
        let result = await work.result
        if tails[key] == tail { tails[key] = nil }
        try result.get()
    }
}

/// Completes a reminder so that one check of a missed every-day reminder means "done for today"
/// (#129). EventKit completes only the current occurrence and moves to the next one after both its
/// due date and now, so a timed miss checked off before its time of day would come back later the
/// same day. In that one case the due date is first moved to today, then completed.
///
/// Every other reminder is a plain `complete(ref, on: date)`, including one whose details can't be
/// read. `date` is the occurrence the caller saw: a second commit with it, after the reminder has
/// moved on, completes nothing (`ItemRepository.complete`). If completing fails after the move, the
/// old due date is put back and the failure is thrown (`DueDateLeftMoved` when that fails too).
func completeReminder(_ ref: AppleItemRef, on date: Date, repository: any ItemRepository,
                      now: Date, calendar: Calendar) async throws {
    try await CompletionGate.shared.run(ref.identifier) {
        try await completeInTurn(ref, on: date, repository: repository, now: now, calendar: calendar)
    }
}

private func completeInTurn(_ ref: AppleItemRef, on date: Date, repository: any ItemRepository,
                            now: Date, calendar: Calendar) async throws {
    guard let details = try? await repository.details(ref),
          let move = moveToToday(details, now: now, calendar: calendar),
          calendar.startOfDay(for: move.missed) <= calendar.startOfDay(for: date) else {
        try await repository.complete(ref, on: date)
        return
    }
    try await repository.update(ref, reminder: ReminderPatch(due: .set(move.today)))
    do {
        try await repository.complete(ref, on: move.today)
    } catch let completeError {
        do {
            try await repository.update(ref, reminder: ReminderPatch(due: .set(move.missed)))
        } catch {
            throw DueDateLeftMoved(underlying: completeError)
        }
        throw completeError
    }
}

/// The due date to move from and to, or nil when the plain complete is already right. A repeat that
/// ends by count, or ended before today, is never moved, nor is one whose time of day does not exist
/// today (the spring-forward gap): saving a shifted time would change the whole series.
private func moveToToday(_ details: ItemDetails, now: Date, calendar: Calendar) -> (missed: Date, today: Date)? {
    let startOfToday = calendar.startOfDay(for: now)
    guard details.isWritable, !details.hasUnrepresentableRepeat, details.dueHasTime,
          let reminder = details.reminder, !reminder.isCompleted,
          let rule = reminder.recurrence, rule.isEveryDay, rule.count == nil,
          rule.until.map({ calendar.startOfDay(for: $0) >= startOfToday }) ?? true,
          let due = reminder.dueDate, due < startOfToday else { return nil }
    let time = calendar.dateComponents([.hour, .minute, .second], from: due)
    guard let today = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                                    second: time.second ?? 0, of: now),
          calendar.component(.hour, from: today) == time.hour,
          calendar.component(.minute, from: today) == time.minute,
          today > now else { return nil }
    return (due, today)
}
