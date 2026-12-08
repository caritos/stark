// ios/Sources/StarkKit/Apple/FirstLoadTracker.swift
import Foundation

/// Drives `AgendaFirstLoad` for the app's Apple overlay and bounds the wait: if the first fetch
/// has not finished `timeout` seconds after it started, the wait ends with `timeoutMessage` as the
/// state's `problem`, so a hung EventKit fetch never leaves a spinner on screen and never shows as
/// a silently empty calendar. A later fetch that lands clears the message.
///
/// The timer runs on an injected `PendingScheduler`, so tests advance it by hand.
@MainActor
public final class FirstLoadTracker {
    public static let timeoutMessage = "Calendar and Reminders are taking longer than expected."

    public static let failedMessage = "Calendar and Reminders could not be loaded."

    public private(set) var state = AgendaFirstLoad() {
        didSet { if state != oldValue { onChange?(state) } }
    }
    /// Called after every change of `state` (never for an unchanged one, so readers do not redraw).
    public var onChange: (@MainActor (AgendaFirstLoad) -> Void)?

    private let timeout: TimeInterval
    private let schedule: PendingScheduler
    private var cancel: (@MainActor () -> Void)?
    /// Identifies the armed timer, so a cancelled one that fires anyway (a scheduler race) does nothing.
    private var token: UUID?

    public init(timeout: TimeInterval = 15,
                schedule: @escaping PendingScheduler = PendingCompletions.liveScheduler) {
        self.timeout = timeout
        self.schedule = schedule
    }

    /// A fetch started with access granted: arms the timeout while the first load is still
    /// waiting, unless one is already armed.
    public func fetchStarted() {
        guard !state.hasFinishedOnce, token == nil else { return }
        let mine = UUID()
        token = mine
        cancel = schedule(timeout) { [weak self] in
            guard let self, self.token == mine else { return }
            self.token = nil
            self.cancel = nil
            self.state.timedOut(message: Self.timeoutMessage)
        }
    }

    /// A fetch's result was applied: the wait is over and any timeout message goes.
    public func fetchLanded() {
        cancelTimeout()
        state.fetchLanded()
    }

    /// The newest fetch failed: the wait is over (the previous snapshot stays); a timeout message
    /// already shown becomes `failedMessage`, since the data is not just slow.
    public func fetchFailed() {
        cancelTimeout()
        state.fetchFinished()
        state.replaceProblem(Self.timeoutMessage, with: Self.failedMessage)
    }

    /// Access went away (the access screen shows instead): stop the timer without ending the wait.
    public func cancelTimeout() {
        cancel?()
        cancel = nil
        token = nil
    }

    /// The owner tapped the message away.
    public func dismissProblem() {
        state.dismissProblem()
    }
}
