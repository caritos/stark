import Foundation

/// Runs `then` once: when `work` returns, or after `timeout` if it has not. For a screen change
/// that prefers to wait for its data but must not be lost to a hung EventKit fetch.
@MainActor
public enum BoundedWait {
    public static func run(timeout: TimeInterval,
                           schedule: PendingScheduler = PendingCompletions.liveScheduler,
                           work: @escaping @MainActor () async -> Void,
                           then: @escaping @MainActor () -> Void) {
        var done = false
        let finish: @MainActor () -> Void = {
            guard !done else { return }
            done = true
            then()
        }
        let cancel = schedule(timeout, finish)
        Task { @MainActor in
            await work()
            cancel()
            finish()
        }
    }
}
