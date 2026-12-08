import Testing
import Foundation
@testable import StarkKit

private let cal = Calendar(identifier: .gregorian)
private func date(_ day: Int, _ hour: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
}

@Suite("Event row time span (#125)")
struct EventRowSpanTests {
    private func spans(start: Date, end: Date?) -> [EventRowSpan?] {
        let snapshot = AppleSnapshot(events: [AppleFixtures.event("e", start: start, end: end)], reminders: [])
        return mergeAppleItems(snapshot: snapshot, in: date(1)...date(20), today: date(1))
            .sorted { $0.occurrence < $1.occurrence }
            .map { $0.eventRowSpan() }
    }

    @Test func multiDayKeepsTheRealEndOnEveryDay() {
        #expect(spans(start: date(6, 14), end: date(8, 11)) == [
            .from(date(6, 14), to: date(8, 11)),
            .from(date(7, 14), to: date(8, 11)),
            .until(date(8, 11)),
        ])
    }

    @Test func overnightSecondDayShowsWhenItEnds() {
        #expect(spans(start: date(6, 22), end: date(7, 2)) == [
            .from(date(6, 22), to: date(7, 2)), .until(date(7, 2)),
        ])
    }

    @Test func singleDayAndNoEnd() {
        #expect(spans(start: date(6, 9), end: date(6, 10)) == [.from(date(6, 9), to: date(6, 10))])
        #expect(spans(start: date(6, 9), end: nil) == [.from(date(6, 9), to: nil)])
    }
}

@Suite("Weekly Review (#125)")
struct WeeklyReviewIssue125Tests {
    private let week = date(7)  // Monday

    @Test func openRowsDueBeforeTodayAreOverdue() {
        let snapshot = AppleSnapshot(events: [], reminders: [
            AppleFixtures.task("late", due: date(8, 9)),
            AppleFixtures.task("today", due: date(10, 7)),
            AppleFixtures.task("later", due: date(11)),
            AppleFixtures.task("done", due: date(8), done: true),
        ])
        let review = WeeklyReview.summary(weekStarting: week, apple: snapshot, today: date(10, 12))
        #expect(review.open.map(\.isOverdue) == [true, false, false])
        #expect(review.completed.map(\.isOverdue) == [false])
    }

    @Test func loadedOnlyOnceTheFetchCoversTheWeek() {
        let range = WeeklyReview.range(forWeekStarting: week)
        #expect(!WeeklyReview.isLoaded(weekStarting: week, fetched: nil))
        #expect(!WeeklyReview.isLoaded(weekStarting: week, fetched: date(1)...date(9)))
        #expect(WeeklyReview.isLoaded(weekStarting: week, fetched: range))
        #expect(WeeklyReview.isLoaded(weekStarting: week, fetched: date(1)...date(20)))
    }
}

@MainActor
private final class Timers {
    var actions: [@MainActor () -> Void] = []
    var cancelled = 0
    var schedule: PendingScheduler {
        { [self] _, action in
            actions.append(action)
            return { [self] in cancelled += 1 }
        }
    }
}

@MainActor
private final class Held {
    var continuation: CheckedContinuation<Void, Never>?
    func wait() async { await withCheckedContinuation { continuation = $0 } }
}

@MainActor
@Suite("Bounded wait (#125)")
struct BoundedWaitTests {
    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    @Test func hungWorkStillRunsThenOnceAfterTheTimeout() async {
        let timers = Timers(), held = Held()
        var ran = 0
        BoundedWait.run(timeout: 2, schedule: timers.schedule, work: { await held.wait() }, then: { ran += 1 })
        await settle()
        #expect(ran == 0)
        timers.actions[0]()
        #expect(ran == 1)
        held.continuation?.resume()
        await settle()
        #expect(ran == 1)
    }

    @Test func finishedWorkRunsThenAndCancelsTheTimer() async {
        let timers = Timers()
        var ran = 0
        BoundedWait.run(timeout: 2, schedule: timers.schedule, work: {}, then: { ran += 1 })
        await settle()
        #expect(ran == 1)
        #expect(timers.cancelled == 1)
        timers.actions[0]()
        #expect(ran == 1)
    }
}
