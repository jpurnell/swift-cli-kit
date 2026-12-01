// AppRunTests.swift
// SwiftCLIKit
// App.run: the loop (RED first). Driven on TestBackend with scripted keys and a manual clock, never a real terminal and never
// real time. Design: project/plans/proposals/2026-11-26_AppRuntime.md §4, §10.

import Foundation
import Testing
@testable import SwiftCLIKit

// MARK: - A counter app (the one in App's doc comment, with a few more messages to exercise commands and subscriptions)

private struct Boom: Error {}

private struct Model: Sendable, Equatable {
    var count = 0
    var ticks = 0
    var loaded: [String] = []
    var size = ""
    var handled: [String] = []
}

private enum Msg: Sendable, Equatable {
    case increment, quit, tick, later, boom, batchQuit
    case loaded(String)
    case resized(Int, Int)
}

/// The counter app. `subscriptions` and `mapEvent` can be replaced to test those hooks.
private func counter(
    subscriptions: (@Sendable (Model) -> [Subscription<Msg>])? = nil,
    mapEvent: (@Sendable (Event) -> Msg?)? = nil
) -> App<Model, Msg> {
    App(
        initialModel: Model(),
        update: { model, msg in
            model.handled.append("\(msg)")
            switch msg {
            case .increment: model.count += 1; return []
            case .quit: return [.quit]
            case .tick: model.ticks += 1; return []
            case .later: return [.delay(.seconds(2), then: .loaded("late"))]
            case .boom: return [.task(perform: { throw Boom() }, onError: { _ in .quit })]
            case .batchQuit: return [.batch([.task { .loaded("a") }, .quit])]
            case .loaded(let s): model.loaded.append(s); return []
            case .resized(let w, let h): model.size = "\(w)x\(h)"; return []
            }
        },
        view: { model in
            { frame in
                frame.writeText("Count: \(model.count)", x: 0, y: 0)
                frame.writeText("Ticks: \(model.ticks) \(model.size)", x: 0, y: 1)
            }
        },
        subscriptions: subscriptions,
        mapEvent: mapEvent ?? { event in
            switch event {
            case .key(.character("+")): return .increment
            case .key(.character("q")): return .quit
            case .key(.character("l")): return .later
            case .key(.character("b")): return .boom
            case .key(.character("x")): return .batchQuit
            case .resize(let w, let h): return .resized(w, h)
            default: return nil
            }
        })
}

// MARK: - Harness

/// Delivers a signal request the way the OS handler would, without sending one.
private final class FakeSignals: SignalSource {
    private let pending = LockedState<SignalRequest?>(nil)
    func send(_ request: SignalRequest) { pending.withLock { $0 = request } }
    func poll() -> SignalRequest? { pending.withLock { request in defer { request = nil }; return request } }
}

/// A run of an app in a task, with a flag for "it has returned".
private final class Run: Sendable {
    let task: Task<Void, Never>
    private let outcome = Recorder<String>()
    init(_ app: App<Model, Msg>, backend: any TerminalBackend, clock: ManualClock, mouse: Bool = false, signals: any SignalSource = FakeSignals()) {
        let outcome = self.outcome
        task = Task {
            do {
                try await app.run(on: backend, clock: clock, mouse: mouse, signals: signals)
                outcome.append("returned")
            } catch {
                outcome.append("threw \(type(of: error))")
            }
        }
    }
    var outcomes: [String] { outcome.values }
    var isDone: Bool { !outcome.values.isEmpty }
    /// Waits, in yields, for the run to finish; cancels it and reports failure if it does not.
    func finishes(yields: Int = 20_000) async -> Bool {
        if await waitUntil(isDone, yields: yields) { return true }
        task.cancel()
        _ = await task.result
        return false
    }
}

private func row(_ buffer: CellBuffer, _ y: Int, width: Int) -> String {
    String((0..<width).map { buffer[$0, y].character }).trimmingCharacters(in: .whitespaces)
}

private let teardown = ["showCursor", "leaveAlternateScreen", "disableRawMode"]
private let setup = ["enableRawMode", "enterAlternateScreen", "hideCursor"]

/// A backend whose size the test can change, forwarding everything else to a `TestBackend`.
private final class ResizableBackend: TerminalBackend, Sendable {
    let inner: TestBackend
    private let size: LockedState<TerminalSize>
    init(columns: Int, rows: Int) {
        inner = TestBackend(width: columns, height: rows)
        size = LockedState(TerminalSize(columns: columns, rows: rows))
    }
    func resize(columns: Int, rows: Int) { size.withLock { $0 = TerminalSize(columns: columns, rows: rows) } }
    func enableRawMode() throws { try inner.enableRawMode() }
    func disableRawMode() { inner.disableRawMode() }
    func readKey() -> Key? { inner.readKey() }
    func nextKey() async -> Key? { await inner.nextKey() }
    func terminalSize() -> TerminalSize { size.withLock { $0 } }
    func write(_ string: String) { inner.write(string) }
    func enterAlternateScreen() { inner.enterAlternateScreen() }
    func leaveAlternateScreen() { inner.leaveAlternateScreen() }
    func enableMouse() { inner.enableMouse() }
    func disableMouse() { inner.disableMouse() }
    func hideCursor() { inner.hideCursor() }
    func showCursor() { inner.showCursor() }
    func present(_ buffer: CellBuffer) { inner.present(buffer) }
}

/// A backend whose raw mode cannot be entered.
private final class RefusingBackend: TerminalBackend, Sendable {
    struct Refused: Error {}
    let log = Recorder<String>()
    func enableRawMode() throws { log.append("enableRawMode"); throw Refused() }
    func disableRawMode() { log.append("disableRawMode") }
    func readKey() -> Key? { nil }
    func terminalSize() -> TerminalSize { TerminalSize(columns: 10, rows: 2) }
    func write(_ string: String) { log.append("write") }
    func enterAlternateScreen() { log.append("enterAlternateScreen") }
    func leaveAlternateScreen() { log.append("leaveAlternateScreen") }
    func enableMouse() { log.append("enableMouse") }
    func disableMouse() { log.append("disableMouse") }
    func hideCursor() { log.append("hideCursor") }
    func showCursor() { log.append("showCursor") }
}

// MARK: - The loop

@Suite("App.run")
struct AppRunTests {

    @Test("the counter: +, +, +, q renders Count: 3, one frame per handled message after the first, and sets up and restores in order")
    func goldenPath() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let run = Run(counter(), backend: backend, clock: clock)
        for key in ["+", "+", "+", "q"] { await backend.inject(.key(.character(Character(key)))) }
        #expect(await run.finishes())
        #expect(run.outcomes == ["returned"])
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 3")
        // Initial frame, plus one for each of the four handled messages.
        #expect(backend.renderHistory.count == 5)
        #expect(backend.callLog == setup + teardown)
    }

    @Test("an event the app does not map is not a message, and does not render")
    func unmappedEvents() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.character("z")))
        await backend.inject(.key(.character("+")))
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 1")
        #expect(backend.renderHistory.count == 3)   // initial, +, q (the z was not a message)
    }

    @Test("messages are handled one at a time, in the order they arrive")
    func ordering() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        for key in ["+", "l", "+", "q"] { await backend.inject(.key(.character(Character(key)))) }
        #expect(await run.finishes())
        #expect(backend.renderHistory.count == 5)
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 2")
    }

    @Test("Ctrl-C quits when the app does not map it, and the app's own mapping wins when it does")
    func controlC() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.ctrlC))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + teardown)

        let own = TestBackend(width: 20, height: 3)
        let ownRun = Run(counter(mapEvent: { event in
            if case .key(.ctrlC) = event { return .increment }
            if case .key(.character("q")) = event { return .quit }
            return nil
        }), backend: own, clock: ManualClock())
        await own.inject(.key(.ctrlC))
        await own.inject(.key(.character("q")))
        #expect(await ownRun.finishes())
        #expect(row(own.currentBuffer, 0, width: 20) == "Count: 1")
    }

    @Test("with mouse requested, tracking is on while running and off after")
    func mouse() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock(), mouse: true)
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + ["enableMouse", "showCursor", "leaveAlternateScreen", "disableMouse", "disableRawMode"])
    }

    @Test("a frame is only the cells that changed after the first")
    func diffRendering() async throws {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.character("+")))
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
        let writes = backend.allWrittenOutput.filter { !$0.isEmpty }
        #expect(writes.count >= 2)
        // The second frame changes one digit; it must be far shorter than redrawing both rows.
        let second = try #require(writes.dropFirst().first)
        let first = try #require(writes.first)
        #expect(second.count < first.count)
    }
}

// MARK: - Every way out restores the terminal

@Suite("App.run: leaving")
struct AppRunLeavingTests {

    @Test("quit")
    func quit() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + teardown)
    }

    @Test("cancelling the task that runs it: run returns, the terminal is restored once, and nothing is left sleeping")
    func cancellation() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let run = Run(counter(), backend: backend, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        run.task.cancel()
        #expect(await run.finishes())
        #expect(run.outcomes == ["returned"])
        #expect(backend.callLog == setup + teardown)
        #expect(clock.sleeperCount == 0)
    }

    @Test("input ending")
    func inputEnds() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.character("+")))
        backend.endInput()
        #expect(await run.finishes())
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 1")
        #expect(backend.callLog == setup + teardown)
    }

    @Test("a task that throws, whose error message quits")
    func failingTask() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        await backend.inject(.key(.character("b")))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + teardown)
    }

    @Test("a quit inside a batch still ends the run, and nothing is left running")
    func batchQuit() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let run = Run(counter(), backend: backend, clock: clock)
        await backend.inject(.key(.character("x")))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + teardown)
        #expect(clock.sleeperCount == 0)
    }

    @Test("an interrupt from the OS, delivered through the signal source and noticed on the next poll")
    func signal() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = FakeSignals()
        let run = Run(counter(), backend: backend, clock: clock, signals: signals)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        signals.send(.quit)
        await clock.advance(by: .milliseconds(100))
        #expect(await run.finishes())
        #expect(backend.callLog == setup + teardown)
        #expect(clock.sleeperCount == 0)
    }

    @Test("when raw mode cannot be entered, run throws that error and touches nothing else")
    func refused() async {
        let backend = RefusingBackend()
        do {
            try await counter().run(on: backend, clock: ManualClock(), mouse: true, signals: FakeSignals())
            Issue.record("run should have thrown")
        } catch let error as RefusingBackend.Refused {
            #expect(backend.log.values == ["enableRawMode"])
            _ = error
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }
}

// MARK: - Commands, subscriptions and resize inside the loop

@Suite("App.run: effects and resize")
struct AppRunEffectsTests {

    @Test("a delay command's message arrives when the clock reaches it, and is handled like any other")
    func delay() async {
        let backend = TestBackend(width: 30, height: 3)
        let clock = ManualClock()
        let run = Run(counter(), backend: backend, clock: clock)
        await backend.inject(.key(.character("l")))
        #expect(await waitUntil(backend.renderHistory.count == 2))
        await clock.advance(by: .seconds(1))
        #expect(backend.renderHistory.count == 2)
        await clock.advance(by: .seconds(1))
        #expect(await waitUntil(backend.renderHistory.count == 3))
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
    }

    @Test("a timer subscription sends a message each interval, and stops when the model stops asking for it")
    func timerSubscription() async {
        let backend = TestBackend(width: 30, height: 3)
        let clock = ManualClock()
        let app = counter(subscriptions: { model in
            model.ticks < 2 ? [.timer(key: "tick", every: .seconds(1)) { .tick }] : []
        })
        let run = Run(app, backend: backend, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        // One interval at a time, waiting for each tick to be handled: the timer skips a tick the loop has not yet taken.
        for expected in 1...2 {
            await clock.advance(by: .seconds(1))
            #expect(await waitUntil(row(backend.currentBuffer, 1, width: 30) == "Ticks: \(expected)"))
        }
        // The model has stopped asking for the subscription: it is cancelled, and only the runtime's own polling still sleeps.
        #expect(await waitUntil(clock.sleeperCount == 1))
        await clock.advance(by: .seconds(5))
        #expect(row(backend.currentBuffer, 1, width: 30) == "Ticks: 2")
        await backend.inject(.key(.character("q")))
        #expect(await run.finishes())
    }

    @Test("a resize reaches the app as an event, and the next frame is drawn at the new size")
    func resize() async {
        let backend = ResizableBackend(columns: 20, rows: 3)
        let clock = ManualClock()
        let run = Run(counter(), backend: backend, clock: clock)
        #expect(await waitUntil(backend.inner.renderHistory.count == 1))
        backend.resize(columns: 30, rows: 4)
        await clock.advance(by: .milliseconds(200))
        #expect(await waitUntil(backend.inner.renderHistory.count == 2))
        #expect(row(backend.inner.currentBuffer, 1, width: 30) == "Ticks: 0 30x4")
        #expect(backend.inner.currentBuffer.width == 30)
        #expect(backend.inner.currentBuffer.height == 4)
        await backend.inner.inject(.key(.character("q")))
        #expect(await run.finishes())
    }
}

// MARK: - Speed

@Suite("App.run: throughput")
struct AppRunThroughputTests {

    @Test("ten thousand messages go through update and render, in order, within a generous bound")
    func tenThousand() async {
        let backend = TestBackend(width: 20, height: 3)
        let run = Run(counter(), backend: backend, clock: ManualClock())
        for _ in 0..<10_000 { await backend.inject(.key(.character("+"))) }
        await backend.inject(.key(.character("q")))
        let finished = await run.finishes(yields: 5_000_000)
        #expect(finished)
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 10000")
    }
}
