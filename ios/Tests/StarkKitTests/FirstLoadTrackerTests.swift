// ios/Tests/StarkKitTests/FirstLoadTrackerTests.swift
import Testing
import Foundation
@testable import StarkKit

/// A scheduler advanced by hand: no test here waits on real time.
@MainActor
private final class ManualTimers {
    struct Timer {
        let delay: TimeInterval
        let action: @MainActor () -> Void
        var isCancelled = false
    }

    private(set) var timers: [Timer] = []

    var schedule: PendingScheduler {
        { [self] delay, action in
            let index = timers.count
            timers.append(Timer(delay: delay, action: action))
            return { [self] in timers[index].isCancelled = true }
        }
    }

    /// Fires timer `index` even if it was cancelled (a scheduler race): a stale timer must do nothing.
    func fire(_ index: Int) { timers[index].action() }
}

/// A fetch that stays open until the test releases it.
private actor HeldFetch {
    private var waiting: CheckedContinuation<[String], Never>?
    var isWaiting: Bool { waiting != nil }

    func fetch() async -> [String] {
        await withCheckedContinuation { waiting = $0 }
    }

    func release(_ rows: [String]) {
        waiting?.resume(returning: rows)
        waiting = nil
    }
}

@MainActor
@Suite("FirstLoadTracker")
struct FirstLoadTrackerTests {
    @Test("a failure after the timeout stops saying it is only slow")
    func failureAfterTimeout() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        timers.fire(0)
        tracker.fetchFailed()
        #expect(tracker.state.problem == FirstLoadTracker.failedMessage)
    }

    private func make() -> (FirstLoadTracker, ManualTimers) {
        let timers = ManualTimers()
        return (FirstLoadTracker(schedule: timers.schedule), timers)
    }

    @Test func aStartedFetchArmsAFifteenSecondTimeoutOnce() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        tracker.fetchStarted()
        #expect(timers.timers.map(\.delay) == [15])
        #expect(tracker.state.isWaiting(access: .granted))
    }

    @Test func aHungFirstFetchEndsTheWaitAndReportsTheError() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        timers.fire(0)
        #expect(!tracker.state.isWaiting(access: .granted))
        #expect(tracker.state.problem == "Calendar and Reminders are taking longer than expected.")
        #expect(tracker.state.problem == FirstLoadTracker.timeoutMessage)
    }

    @Test func aLaterSuccessClearsTheErrorAndShowsTheData() async {
        let (tracker, timers) = make()
        let gate = LatestReloadGate()
        let held = HeldFetch()
        var shown: [String] = []
        tracker.fetchStarted()
        let reload = Task { @MainActor in
            await gate.run(active: true,
                           fetch: { await held.fetch() },
                           apply: { rows in shown = rows; tracker.fetchLanded() },
                           failed: { _ in tracker.fetchFailed() },
                           clear: {})
        }
        var spins = 0
        while !(await held.isWaiting), spins < 10_000 { spins += 1; await Task.yield() }
        #expect(await held.isWaiting)
        timers.fire(0)
        #expect(tracker.state.problem == FirstLoadTracker.timeoutMessage)
        #expect(shown.isEmpty)

        await held.release(["Dentist"])
        await reload.value
        #expect(shown == ["Dentist"])
        #expect(tracker.state.problem == nil)
        #expect(!tracker.state.isWaiting(access: .granted))
    }

    @Test func landingInTimeCancelsTheTimeoutAndAStaleFireDoesNothing() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        tracker.fetchLanded()
        #expect(timers.timers[0].isCancelled)
        timers.fire(0)
        #expect(tracker.state.problem == nil)
        #expect(tracker.state.hasFinishedOnce)
    }

    @Test func aFailureEndsTheWaitWithoutTheTimeoutMessage() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        tracker.fetchFailed()
        #expect(timers.timers[0].isCancelled)
        #expect(!tracker.state.isWaiting(access: .granted))
        #expect(tracker.state.problem == nil)
    }

    @Test func noTimeoutIsArmedOnceTheFirstLoadFinished() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        tracker.fetchLanded()
        tracker.fetchStarted()
        #expect(timers.timers.count == 1)
    }

    @Test func losingAccessCancelsThePendingTimeout() {
        // The access screen shows instead; a timer firing later must not put a banner over it.
        let (tracker, timers) = make()
        tracker.fetchStarted()
        tracker.cancelTimeout()
        #expect(timers.timers[0].isCancelled)
        timers.fire(0)
        #expect(tracker.state.problem == nil)
        #expect(!tracker.state.hasFinishedOnce)
        // Access granted again: the next fetch arms a fresh timeout.
        tracker.fetchStarted()
        #expect(timers.timers.count == 2)
    }

    @Test func dismissingHidesTheMessageOnly() {
        let (tracker, timers) = make()
        tracker.fetchStarted()
        timers.fire(0)
        tracker.dismissProblem()
        #expect(tracker.state.problem == nil)
        #expect(tracker.state.hasFinishedOnce)
    }

    @Test func onChangeFiresOnlyWhenTheStateChanges() {
        let (tracker, timers) = make()
        var changes: [AgendaFirstLoad] = []
        tracker.onChange = { changes.append($0) }
        tracker.fetchStarted()
        timers.fire(0)
        tracker.fetchFailed()
        tracker.fetchLanded()
        tracker.fetchLanded()
        #expect(changes.map(\.problem) == [FirstLoadTracker.timeoutMessage, FirstLoadTracker.failedMessage, nil])
    }
}
