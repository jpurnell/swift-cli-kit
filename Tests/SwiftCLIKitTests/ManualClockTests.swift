// ManualClockTests.swift
// SwiftCLIKit
// ManualClock: virtual time for testing code that sleeps (RED first). Design: project/plans/proposals/2026-11-26_AppRuntime.md §6, §10.

import Testing
@testable import SwiftCLIKit

/// Lets cooperative tasks run until `condition` holds, in yields, not wall-clock time: a test that never meets it fails
/// the same way every run.
func waitUntil(_ condition: @autoclosure () -> Bool, yields: Int = 2_000) async -> Bool {
    for _ in 0..<yields {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// A thread-safe list a `@Sendable` closure can append to.
final class Recorder<Element: Sendable>: Sendable {
    private let storage = LockedState<[Element]>([])
    func append(_ element: Element) { storage.withLock { $0.append(element) } }
    var values: [Element] { storage.withLock { $0 } }
}

@Suite("ManualClock")
struct ManualClockTests {

    @Test("time starts at zero and moves only when advanced")
    func startsAtZero() async {
        let clock = ManualClock()
        #expect(clock.now == ManualClock.Instant(offset: .zero))
        await clock.advance(by: .seconds(5))
        #expect(clock.now == ManualClock.Instant(offset: .seconds(5)))
    }

    @Test("sleeping until a time already passed returns at once")
    func pastDeadline() async throws {
        let clock = ManualClock()
        await clock.advance(by: .seconds(10))
        try await clock.sleep(until: ManualClock.Instant(offset: .seconds(3)))
        #expect(clock.now == ManualClock.Instant(offset: .seconds(10)))   // it returned, and time did not move
    }

    @Test("a sleeper wakes only when time reaches its deadline")
    func wakesAtDeadline() async {
        let clock = ManualClock()
        let woke = Recorder<String>()
        let task = Task { try await clock.sleep(for: .seconds(10)); woke.append("woke") }
        #expect(await waitUntil(clock.sleeperCount == 1))
        await clock.advance(by: .seconds(9))
        #expect(woke.values.isEmpty)
        await clock.advance(by: .seconds(1))
        #expect(await waitUntil(woke.values == ["woke"]))
        _ = await task.result
    }

    @Test("a loop of sleeps fires once per interval, however far time is advanced at once")
    func timerLoop() async {
        let clock = ManualClock()
        let ticks = Recorder<Int>()
        let task = Task {
            var n = 0
            while !Task.isCancelled {
                try await clock.sleep(for: .seconds(1))
                n += 1
                ticks.append(n)
            }
        }
        #expect(await waitUntil(clock.sleeperCount == 1))
        await clock.advance(by: .seconds(3))
        #expect(ticks.values == [1, 2, 3])
        task.cancel()
        _ = await task.result
    }

    @Test("sleepers wake in deadline order, not the order they began sleeping")
    func deadlineOrder() async {
        let clock = ManualClock()
        let order = Recorder<String>()
        let late = Task { try await clock.sleep(for: .seconds(20)); order.append("late") }
        #expect(await waitUntil(clock.sleeperCount == 1))
        let early = Task { try await clock.sleep(for: .seconds(5)); order.append("early") }
        #expect(await waitUntil(clock.sleeperCount == 2))
        await clock.advance(by: .seconds(30))
        #expect(order.values == ["early", "late"])
        _ = await (late.result, early.result)
    }

    @Test("cancelling a sleeping task ends its sleep with CancellationError and leaves no sleeper behind")
    func cancellation() async {
        let clock = ManualClock()
        let task = Task { try await clock.sleep(for: .seconds(100)) }
        #expect(await waitUntil(clock.sleeperCount == 1))
        task.cancel()
        let result = await task.result
        if case .failure(let error) = result { #expect(error is CancellationError) } else { Issue.record("expected cancellation") }
        #expect(clock.sleeperCount == 0)
    }

    @Test("an already cancelled task does not sleep at all")
    func alreadyCancelled() async {
        let clock = ManualClock()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(for: .seconds(100))
        }
        let result = await task.result
        if case .failure(let error) = result { #expect(error is CancellationError) } else { Issue.record("expected cancellation") }
        #expect(clock.sleeperCount == 0)
    }

    @Test("instants add, compare and measure like durations")
    func instants() {
        let a = ManualClock.Instant(offset: .seconds(2))
        let b = a.advanced(by: .seconds(3))
        #expect(b == ManualClock.Instant(offset: .seconds(5)))
        #expect(a < b)
        #expect(a.duration(to: b) == .seconds(3))
    }
}
