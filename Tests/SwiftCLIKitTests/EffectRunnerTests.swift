// EffectRunnerTests.swift
// SwiftCLIKit
// Running Cmds and keeping Subscriptions alive for the App runtime (RED first). Time comes only from the injected clock.
// Design: project/plans/proposals/2026-11-26_AppRuntime.md §4 step 5, §10.

import Testing
@testable import SwiftCLIKit

/// What the runner posts: the message, and whether the message came with a "delivered" callback.
private struct Posted: Sendable, Equatable {
    var message: String
    var hasDeliveryCallback: Bool
}

/// A runner wired to a recorder and a manual clock.
private struct Rig {
    let clock = ManualClock()
    let posted = Recorder<Posted>()
    let deliveries = Recorder<String>()
    let runner: EffectRunner<String>

    init() {
        let posted = self.posted
        let deliveries = self.deliveries
        runner = EffectRunner<String>(clock: clock) { message, delivered in
            posted.append(Posted(message: message, hasDeliveryCallback: delivered != nil))
            if let delivered { deliveries.append(message); delivered() }
        }
    }

    var messages: [String] { posted.values.map(\.message) }
}

/// Posts but never calls the delivery callback, as a runtime whose consumer has not caught up would.
private struct SlowConsumerRig {
    let clock = ManualClock()
    let posted = Recorder<String>()
    let callbacks = Recorder<@Sendable () -> Void>()
    let runner: EffectRunner<String>

    init() {
        let posted = self.posted
        let callbacks = self.callbacks
        runner = EffectRunner<String>(clock: clock) { message, delivered in
            posted.append(message)
            if let delivered { callbacks.append(delivered) }
        }
    }
}

/// A gate a task can wait on until a test opens it.
private final class Gate: Sendable {
    private let continuation = LockedState<CheckedContinuation<Void, Never>?>(nil)
    private let opened = LockedState(false)
    func wait() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let resumeNow = opened.withLock { $0 }
            if resumeNow { c.resume() } else { continuation.withLock { $0 = c } }
        }
    }
    func open() {
        opened.withLock { $0 = true }
        continuation.withLock { c in c?.resume(); c = nil }
    }
}

@Suite("EffectRunner: commands")
struct EffectRunnerCommandTests {

    @Test("none does nothing and does not quit")
    func none() async {
        let rig = Rig()
        #expect(rig.runner.run(.none) == false)
        await Task.yield()
        #expect(rig.messages.isEmpty)
    }

    @Test("quit says so, and posts nothing")
    func quit() {
        let rig = Rig()
        #expect(rig.runner.run(.quit) == true)
        #expect(rig.messages.isEmpty)
    }

    @Test("a task posts the message it produces")
    func task() async {
        let rig = Rig()
        #expect(rig.runner.run(.task { "done" }) == false)
        #expect(await waitUntil(rig.messages == ["done"]))
    }

    @Test("a task that throws posts the message made from the error; one that succeeds posts its own")
    func taskWithError() async {
        struct Boom: Error {}
        let rig = Rig()
        _ = rig.runner.run(.task(perform: { throw Boom() }, onError: { _ in "failed" }))
        _ = rig.runner.run(.task(perform: { "fine" }, onError: { _ in "failed" }))
        #expect(await waitUntil(rig.messages.count == 2))
        #expect(Set(rig.messages) == ["failed", "fine"])
    }

    @Test("a batch runs every member, and says quit if any member does")
    func batch() async {
        let rig = Rig()
        let quits = rig.runner.run(.batch([.task { "a" }, .quit, .task { "b" }]))
        #expect(quits == true)
        #expect(await waitUntil(rig.messages.count == 2))
        #expect(Set(rig.messages) == ["a", "b"])
    }

    @Test("a nested batch is searched for quit too")
    func nestedBatch() {
        let rig = Rig()
        #expect(rig.runner.run(.batch([.none, .batch([.none, .quit])])) == true)
        #expect(rig.runner.run(.batch([.none, .batch([.none])])) == false)
    }

    @Test("a delay posts only after the clock reaches it")
    func delay() async {
        let rig = Rig()
        _ = rig.runner.run(.delay(.seconds(5), then: "later"))
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        await rig.clock.advance(by: .seconds(4))
        #expect(rig.messages.isEmpty)
        await rig.clock.advance(by: .seconds(1))
        #expect(await waitUntil(rig.messages == ["later"]))
    }

    @Test("a delay counts from when it was issued, however late its task starts running")
    func delayFromIssue() async {
        let rig = Rig()
        _ = rig.runner.run(.delay(.seconds(5), then: "x"))
        await rig.clock.advance(by: .seconds(5))   // deliberately without waiting for the task to start sleeping
        #expect(await waitUntil(rig.messages == ["x"]))
    }

    @Test("delays fire in time order, whatever order they were started in")
    func delayOrder() async {
        let rig = Rig()
        _ = rig.runner.run(.delay(.seconds(20), then: "second"))
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        _ = rig.runner.run(.delay(.seconds(5), then: "first"))
        #expect(await waitUntil(rig.clock.sleeperCount == 2))
        await rig.clock.advance(by: .seconds(30))
        #expect(await waitUntil(rig.messages == ["first", "second"]))
    }

    @Test("cancelling everything stops a pending delay: it never posts, and nothing is left sleeping")
    func cancelDelay() async {
        let rig = Rig()
        _ = rig.runner.run(.delay(.seconds(5), then: "never"))
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        rig.runner.cancelAll()
        #expect(await waitUntil(rig.clock.sleeperCount == 0))
        await rig.clock.advance(by: .seconds(10))
        #expect(rig.messages.isEmpty)
    }

    @Test("a task cancelled while it runs does not post its result when it finishes")
    func cancelRunningTask() async {
        let rig = Rig()
        let gate = Gate()
        _ = rig.runner.run(.task { await gate.wait(); return "late" })
        #expect(await waitUntil(rig.runner.runningCommandCount == 1))
        rig.runner.cancelAll()
        gate.open()
        #expect(await waitUntil(rig.runner.runningCommandCount == 0))
        #expect(rig.messages.isEmpty)
    }

    @Test("after cancelling everything, new commands do nothing")
    func nothingAfterCancel() async {
        let rig = Rig()
        rig.runner.cancelAll()
        _ = rig.runner.run(.task { "x" })
        _ = rig.runner.run(.delay(.seconds(1), then: "y"))
        await rig.clock.advance(by: .seconds(5))
        #expect(rig.messages.isEmpty)
        #expect(rig.runner.runningCommandCount == 0)
    }

    @Test("a finished command is forgotten, so a long-running app does not accumulate them")
    func forgetsFinished() async {
        let rig = Rig()
        for n in 0..<50 { _ = rig.runner.run(.task { "m\(n)" }) }
        #expect(await waitUntil(rig.messages.count == 50))
        #expect(await waitUntil(rig.runner.runningCommandCount == 0))
    }
}

@Suite("EffectRunner: subscriptions")
struct EffectRunnerSubscriptionTests {

    private func tick(_ key: String = "tick", every seconds: Int = 1, says text: String = "tick") -> Subscription<String> {
        .timer(key: key, every: .seconds(seconds)) { text }
    }

    @Test("a timer posts once per interval")
    func timer() async {
        let rig = Rig()
        rig.runner.reconcile([tick()])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        await rig.clock.advance(by: .seconds(3))
        #expect(rig.messages == ["tick", "tick", "tick"])
    }

    @Test("a timer's first tick is one interval after it was started, however late its task starts running")
    func timerFromStart() async {
        let rig = Rig()
        rig.runner.reconcile([tick()])
        await rig.clock.advance(by: .seconds(1))   // deliberately without waiting for the task to start sleeping
        #expect(await waitUntil(rig.messages == ["tick"]))
    }

    @Test("reconciling the same key again does not restart it")
    func sameKeyKept() async {
        let rig = Rig()
        rig.runner.reconcile([tick()])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        rig.runner.reconcile([tick()])
        rig.runner.reconcile([tick()])
        await Task.yield()
        #expect(rig.clock.sleeperCount == 1)
        #expect(rig.runner.subscriptionKeys == ["tick"])
        await rig.clock.advance(by: .seconds(2))
        #expect(rig.messages == ["tick", "tick"])
    }

    @Test("a key that is no longer wanted is stopped and leaves nothing sleeping")
    func removedKeyStops() async {
        let rig = Rig()
        rig.runner.reconcile([tick()])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        rig.runner.reconcile([])
        #expect(await waitUntil(rig.clock.sleeperCount == 0))
        await rig.clock.advance(by: .seconds(5))
        #expect(rig.messages.isEmpty)
        #expect(rig.runner.subscriptionKeys.isEmpty)
    }

    @Test("a new key starts beside the ones already running")
    func newKeyAdded() async {
        let rig = Rig()
        rig.runner.reconcile([tick("a", every: 1, says: "A")])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        rig.runner.reconcile([tick("a", every: 1, says: "A"), tick("b", every: 2, says: "B")])
        #expect(await waitUntil(rig.clock.sleeperCount == 2))
        await rig.clock.advance(by: .seconds(2))
        #expect(rig.messages.filter { $0 == "A" }.count == 2)
        #expect(rig.messages.filter { $0 == "B" }.count == 1)
    }

    @Test("the none subscription, and a repeated key in one list, are ignored")
    func ignored() async {
        let rig = Rig()
        rig.runner.reconcile([.none, tick(says: "first"), tick(says: "second")])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        #expect(rig.runner.subscriptionKeys == ["tick"])
        await rig.clock.advance(by: .seconds(1))
        #expect(rig.messages == ["first"])
    }

    @Test("a stream subscription posts what its producer yields, until the producer says it is done")
    func stream() async {
        let rig = Rig()
        let remaining = LockedState(["x", "y", "z"])
        rig.runner.reconcile([.stream(key: "feed") { remaining.withLock { $0.isEmpty ? nil : $0.removeFirst() } }])
        #expect(await waitUntil(rig.messages == ["x", "y", "z"]))
    }

    @Test("a finished stream is not started again just because it is still in the list")
    func finishedStreamStaysFinished() async {
        let rig = Rig()
        let starts = LockedState(0)
        let sub = Subscription<String>.stream(key: "once") {
            starts.withLock { $0 += 1 }
            return nil
        }
        rig.runner.reconcile([sub])
        #expect(await waitUntil(starts.withLock { $0 } == 1))
        rig.runner.reconcile([sub])
        rig.runner.reconcile([sub])
        await Task.yield()
        #expect(starts.withLock { $0 } == 1)
    }

    @Test("a timer does not pile up ticks behind a consumer that has not caught up")
    func coalesces() async {
        let rig = SlowConsumerRig()
        rig.runner.reconcile([.timer(key: "t", every: .seconds(1)) { "tick" }])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        await rig.clock.advance(by: .seconds(5))
        #expect(rig.posted.values == ["tick"])
        // The consumer catches up: the next tick is posted.
        rig.callbacks.values.first?()
        await rig.clock.advance(by: .seconds(1))
        #expect(rig.posted.values == ["tick", "tick"])
    }

    @Test("timer ticks carry a delivery callback; one-off command messages do not")
    func deliveryCallbacks() async {
        let rig = Rig()
        _ = rig.runner.run(.task { "cmd" })
        rig.runner.reconcile([tick()])
        #expect(await waitUntil(rig.clock.sleeperCount == 1))
        await rig.clock.advance(by: .seconds(1))
        #expect(await waitUntil(rig.posted.values.count == 2))
        #expect(rig.posted.values.first { $0.message == "cmd" }?.hasDeliveryCallback == false)
        #expect(rig.posted.values.first { $0.message == "tick" }?.hasDeliveryCallback == true)
    }

    @Test("cancelling everything stops every subscription")
    func cancelAll() async {
        let rig = Rig()
        rig.runner.reconcile([tick("a"), tick("b", every: 2)])
        #expect(await waitUntil(rig.clock.sleeperCount == 2))
        rig.runner.cancelAll()
        #expect(await waitUntil(rig.clock.sleeperCount == 0))
        await rig.clock.advance(by: .seconds(10))
        #expect(rig.messages.isEmpty)
    }
}
