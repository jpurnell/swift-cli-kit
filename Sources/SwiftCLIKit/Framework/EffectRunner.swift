// EffectRunner.swift
// SwiftCLIKit
//
// Interprets `Cmd` and `Subscription` for the App runtime. Commands and subscriptions run as child tasks and post their messages
// back; the runtime's single loop is the only thing that calls `update`. Time comes only from the injected clock.

import Foundation

/// Runs the effects an app asks for and posts the messages they produce.
///
/// ``run(_:)`` interprets a ``Cmd``; ``reconcile(_:)`` makes the running ``Subscription``s match a list, by key. Everything runs as
/// child tasks, and ``cancelAll()`` stops them all, after which nothing is posted and nothing new starts.
final class EffectRunner<Message: Sendable>: Sendable {

    /// Delivers a message to the runtime. The second argument, when present, must be called once the runtime has taken the message
    /// off its queue; a timer uses it to avoid posting a tick while the last one is still waiting.
    typealias Post = @Sendable (Message, (@Sendable () -> Void)?) -> Void

    private struct State {
        var commands: [UInt64: Task<Void, Never>] = [:]
        /// Commands that finished before their task was recorded: the record is then never made.
        var finishedEarly: Set<UInt64> = []
        var nextID: UInt64 = 0
        var subscriptions: [String: Task<Void, Never>] = [:]
        var isCancelled = false
    }

    private let clock: any Clock<Duration>
    private let post: Post
    private let state = LockedState(State())

    /// Creates a runner that sleeps on `clock` and delivers messages through `post`.
    init(clock: any Clock<Duration>, post: @escaping Post) {
        self.clock = clock
        self.post = post
    }

    /// How many commands are running right now.
    var runningCommandCount: Int { state.withLock { $0.commands.count } }

    /// The keys of the subscriptions being kept, including streams that have finished.
    var subscriptionKeys: Set<String> { state.withLock { Set($0.subscriptions.keys) } }

    // MARK: - Commands

    /// Interprets `cmd`, starting whatever it asks for, and says whether it contains ``Cmd/quit``.
    ///
    /// The quit is for the caller to act on (the loop ends after the current message's render); everything else in the command
    /// still runs.
    @discardableResult
    func run(_ cmd: Cmd<Message>) -> Bool {
        switch cmd.kind {
        case .empty:
            return false
        case .terminate:
            return true
        case .task(let work):
            let post = post
            spawn {
                let message = await work()
                if !Task.isCancelled { post(message, nil) }
            }
            return false
        case .taskWithError(let perform, let onError):
            let post = post
            spawn {
                do {
                    let message = try await perform()
                    if !Task.isCancelled { post(message, nil) }
                } catch is CancellationError {
                    RuntimeDiagnostics.logger.debug("A command was cancelled before it finished.")
                    return
                } catch {
                    RuntimeDiagnostics.logger.debug("A command failed; the message its onError makes is posted instead.")
                    if !Task.isCancelled { post(onError(error), nil) }
                }
            }
            return false
        case .batch(let members):
            var quits = false
            for member in members where run(member) { quits = true }
            return quits
        case .delay(let duration, let message):
            let erased: any Clock<Duration> = clock
            let work = delayWork(clock: erased, duration: duration, message: message, post: post)
            spawn(work)
            return false
        }
    }

    private func spawn(_ work: @escaping @Sendable () async -> Void) {
        let id = state.withLock { state -> UInt64? in
            guard !state.isCancelled else { return nil }
            state.nextID += 1
            return state.nextID
        }
        guard let id else { return }
        let task = Task { [self] in
            await work()
            finish(id)
        }
        state.withLock { state in
            if state.finishedEarly.remove(id) == nil {
                state.commands[id] = task
            }
        }
    }

    private func finish(_ id: UInt64) {
        state.withLock { state in
            if state.commands.removeValue(forKey: id) == nil {
                state.finishedEarly.insert(id)
            }
        }
    }

    // MARK: - Subscriptions

    /// Makes the running subscriptions match `wanted`, by key: a key no longer in the list is stopped, a new key is started, and
    /// a key already running is left alone (the key is what identifies a subscription, so a changed interval needs a new key).
    ///
    /// ``Subscription/none`` is ignored, and if a key appears twice in one list the first wins. A stream that has finished stays
    /// recorded until its key leaves the list, so it is not started again.
    func reconcile(_ wanted: [Subscription<Message>]) {
        var seen = Set<String>()
        let unique = wanted.filter { subscription in
            if case .empty = subscription.kind { return false }
            return seen.insert(subscription.key).inserted
        }
        let (clock, post) = (clock, post)
        let wantedKeys = seen
        let stopped = state.withLock { state -> [Task<Void, Never>] in
            guard !state.isCancelled else { return [] }
            var stopped: [Task<Void, Never>] = []
            for (key, task) in state.subscriptions where !wantedKeys.contains(key) {
                stopped.append(task)
                state.subscriptions.removeValue(forKey: key)
            }
            for subscription in unique where state.subscriptions[subscription.key] == nil {
                state.subscriptions[subscription.key] = Self.start(subscription, clock: clock, post: post)
            }
            return stopped
        }
        for task in stopped { task.cancel() }
    }

    private static func start(_ subscription: Subscription<Message>, clock: any Clock<Duration>, post: @escaping Post) -> Task<Void, Never> {
        switch subscription.kind {
        case .empty:
            return Task {}
        case .timer(let interval, let make):
            return timerTask(clock: clock, interval: interval, make: make, post: post)
        case .asyncStream(let producer):
            return Task {
                while !Task.isCancelled {
                    guard let message = await producer() else { return }
                    post(message, nil)
                }
            }
        }
    }

    // MARK: - Stopping

    /// Stops every command and subscription. Nothing is posted after this, and nothing new starts.
    func cancelAll() {
        let tasks = state.withLock { state -> [Task<Void, Never>] in
            state.isCancelled = true
            let all = Array(state.commands.values) + Array(state.subscriptions.values)
            state.commands.removeAll()
            state.subscriptions.removeAll()
            return all
        }
        for task in tasks { task.cancel() }
    }
}

// MARK: - Deadlines
//
// Free generic functions, not methods: they take the clock as a generic parameter, which is how an `any Clock<Duration>` is
// opened to use its `Instant`.

/// A delay counts from when it was issued, not from when its task gets to run, so the time it fires does not depend on scheduling.
private func delayWork<C: Clock<Duration>, Message: Sendable>(
    clock: C, duration: Duration, message: Message,
    post: @escaping @Sendable (Message, (@Sendable () -> Void)?) -> Void
) -> @Sendable () async -> Void {
    let deadline = clock.now.advanced(by: duration)
    return { [deadline] in
        do {
            try await clock.sleep(until: deadline, tolerance: nil)
        } catch {
            RuntimeDiagnostics.logger.debug("A delay was cancelled before it fired.")
            return   // nothing to post
        }
        if !Task.isCancelled { post(message, nil) }
    }
}

/// A timer is fixed-rate: its first deadline is one interval from when it was started, and each later one an interval after the
/// last, so ticks do not drift with how long handling takes.
private func timerTask<C: Clock<Duration>, Message: Sendable>(
    clock: C, interval: Duration, make: @escaping @Sendable () -> Message,
    post: @escaping @Sendable (Message, (@Sendable () -> Void)?) -> Void
) -> Task<Void, Never> {
    let first = clock.now.advanced(by: interval)
    return Task { [first] in
        var next = first
        let pending = LockedState(false)
        while !Task.isCancelled {
            do {
                try await clock.sleep(until: next, tolerance: nil)
            } catch {
                RuntimeDiagnostics.logger.debug("A timer subscription was cancelled.")
                return
            }
            next = next.advanced(by: interval)
            // Skip the tick if the last one has not been taken off the queue: a slow update cannot build a backlog.
            let skip = pending.withLock { isPending -> Bool in
                if isPending { return true }
                isPending = true
                return false
            }
            if skip { continue }
            post(make()) { pending.withLock { $0 = false } }
        }
    }
}
