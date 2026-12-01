// ManualClock.swift
// SwiftCLIKit
//
// Virtual time. `App.run(on:clock:)` takes its time only from the clock it is given, so a test hands it a `ManualClock` and
// moves time by hand: no real waiting, and the same script gives the same result every run.

import Foundation

/// A clock that moves only when told to.
///
/// Code that sleeps on it (a ``Cmd/delay(_:then:)``, a timer ``Subscription``, the runtime's own polling) wakes when
/// ``advance(by:)`` carries time to its deadline, and not before.
///
/// ```swift
/// let clock = ManualClock()
/// let task = Task { try await clock.sleep(for: .seconds(10)); print("ten seconds later") }
/// await clock.advance(by: .seconds(10))   // the task wakes
/// ```
public final class ManualClock: Clock, Sendable {
    /// A point in a ``ManualClock``'s time: how far the clock has been moved from its start.
    public struct Instant: InstantProtocol, Hashable, Sendable {
        /// The time since the clock began.
        public var offset: Duration

        /// Creates an instant at `offset` from the start.
        public init(offset: Duration) {
            self.offset = offset
        }

        /// This instant moved forward by `duration` (backward if negative).
        public func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        /// The time from this instant to `other` (negative if `other` is earlier).
        public func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        /// Whether `lhs` is earlier than `rhs`.
        public static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [UInt64: Sleeper] = [:]
        var nextID: UInt64 = 0
        /// Bumped whenever a sleeper is added or removed, so ``advance(by:)`` can tell when things have gone quiet.
        var changes = 0
    }

    private let state = LockedState(State())

    /// Creates a clock at time zero.
    public init() {}

    /// The clock's current time.
    public var now: Instant { state.withLock { $0.now } }

    /// Zero: time moves by exactly the amount it is advanced.
    public var minimumResolution: Duration { .zero }

    /// How many tasks are asleep on this clock right now.
    public var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    /// Suspends until the clock's time reaches `deadline`, or throws `CancellationError` if the task is cancelled first.
    /// `tolerance` is ignored: this clock wakes sleepers exactly when time reaches them.
    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        let id = state.withLock { state -> UInt64 in
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> Bool? in
                    if deadline <= state.now { return true }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    state.changes += 1
                    return nil
                }
                if outcome == true {
                    continuation.resume()
                } else if Task.isCancelled {
                    // Cancelled between the check above and registering: the handler ran before there was anything to remove.
                    cancelSleeper(id)
                }
            }
        } onCancel: {
            cancelSleeper(id)
        }
    }

    private func cancelSleeper(_ id: UInt64) {
        let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
            guard let sleeper = state.sleepers.removeValue(forKey: id) else { return nil }
            state.changes += 1
            return sleeper.continuation
        }
        continuation?.resume(throwing: CancellationError())
    }

    /// Moves time forward by `duration`, waking each sleeper whose deadline it reaches, earliest first.
    ///
    /// It wakes one sleeper at a time and waits for things to settle before the next, so a loop that sleeps again after each wake
    /// (a timer) fires once per interval even when `duration` spans several. On return, every task that was woken has run as far
    /// as it can without more time.
    public func advance(by duration: Duration) async {
        let target = state.withLock { $0.now.advanced(by: duration) }
        while let continuation = takeNextSleeper(dueBy: target) {
            continuation.resume()
            await settle()
        }
        state.withLock { state in
            if state.now < target { state.now = target }
        }
        await settle()
    }

    /// Removes and returns the earliest sleeper whose deadline is at or before `target`, moving time to that deadline; `nil` when
    /// none is due.
    private func takeNextSleeper(dueBy target: Instant) -> CheckedContinuation<Void, any Error>? {
        state.withLock { state in
            guard let next = state.sleepers.min(by: { $0.value.deadline < $1.value.deadline }),
                  next.value.deadline <= target else { return nil }
            state.sleepers.removeValue(forKey: next.key)
            state.changes += 1
            if next.value.deadline > state.now { state.now = next.value.deadline }
            return next.value.continuation
        }
    }

    /// Yields until nothing has started or stopped sleeping for a while: the tasks woken so far have gone as far as they will.
    private func settle() async {
        var last = state.withLock { $0.changes }
        var quiet = 0
        while quiet < 100 {
            await Task.yield()
            let current = state.withLock { $0.changes }
            if current == last {
                quiet += 1
            } else {
                last = current
                quiet = 0
            }
        }
    }
}
