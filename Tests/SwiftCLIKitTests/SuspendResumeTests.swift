// SuspendResumeTests.swift
// SwiftCLIKit: Ctrl-Z. The terminal is put back before the process stops, set up again and fully redrawn when it continues
// (RED first). Design: ADR-002 and Documentation/RunningAnAppGuide.md.

import Testing
import Foundation
@testable import SwiftCLIKit

private let setup = ["enableRawMode", "enterAlternateScreen", "hideCursor"]
private let teardown = ["showCursor", "leaveAlternateScreen", "disableRawMode"]

// MARK: - TerminalSession

@Suite("TerminalSession suspend and resume")
struct TerminalSessionSuspendTests {

    @Test("suspending puts the terminal back, exactly as closing does")
    func suspendRestores() throws {
        let backend = TestBackend(width: 10, height: 3)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.suspend()
        #expect(backend.callLog == setup + teardown)
    }

    @Test("resuming sets it up again, mouse tracking included when it was on")
    func resumeReenters() throws {
        let backend = TestBackend(width: 10, height: 3)
        let session = TerminalSession(backend: backend, mouse: true)
        try session.open()
        session.suspend()
        try session.resume()
        #expect(backend.callLog == setup + ["enableMouse"] + ["showCursor", "leaveAlternateScreen", "disableMouse", "disableRawMode"]
                + setup + ["enableMouse"])
    }

    @Test("suspending twice, or resuming when not suspended, does nothing")
    func idempotent() throws {
        let backend = TestBackend(width: 10, height: 3)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.resume()                       // never opened, never suspended
        #expect(backend.callLog.isEmpty)
        try session.open()
        try session.resume()                       // open, not suspended
        session.suspend()
        session.suspend()
        #expect(backend.callLog == setup + teardown)
    }

    @Test("closing a suspended session adds nothing, and a closed session cannot be resumed")
    func closeAfterSuspend() throws {
        let backend = TestBackend(width: 10, height: 3)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.suspend()
        session.close()
        try session.resume()
        #expect(backend.callLog == setup + teardown)
    }

    @Test("a resume that cannot enter raw mode throws and leaves the terminal as it was restored")
    func resumeFails() throws {
        let backend = FlakyRawBackend(failFrom: 2)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.suspend()
        #expect(throws: FlakyRawBackend.Refused.self) { try session.resume() }
        #expect(backend.inner.callLog == setup + teardown)
    }
}

/// A backend whose raw mode can be entered the first `failFrom - 1` times and then not.
final class FlakyRawBackend: TerminalBackend, Sendable {
    struct Refused: Error {}
    let inner = TestBackend(width: 20, height: 3)
    private let failFrom: Int
    private let enables = LockedState(0)
    init(failFrom: Int) { self.failFrom = failFrom }
    func enableRawMode() throws {
        let n = enables.withLock { count -> Int in count += 1; return count }
        if n >= failFrom { throw Refused() }
        try inner.enableRawMode()
    }
    func disableRawMode() { inner.disableRawMode() }
    func readKey() -> Key? { inner.readKey() }
    func nextKey() async -> Key? { await inner.nextKey() }
    func terminalSize() -> TerminalSize { inner.terminalSize() }
    func write(_ string: String) { inner.write(string) }
    func enterAlternateScreen() { inner.enterAlternateScreen() }
    func leaveAlternateScreen() { inner.leaveAlternateScreen() }
    func enableMouse() { inner.enableMouse() }
    func disableMouse() { inner.disableMouse() }
    func hideCursor() { inner.hideCursor() }
    func showCursor() { inner.showCursor() }
    func present(_ buffer: CellBuffer) { inner.present(buffer) }
}

// MARK: - The runtime

/// A signal source the test drives, that records when the runtime asks it to stop the process and what the terminal looked
/// like at that moment.
private final class StoppingSignals: SignalSource {
    private let pending = LockedState<[SignalRequest]>([])
    let stops = Recorder<[String]>()
    private let backend: TestBackend
    /// Whether this environment can suspend at all (it cannot over `ssh -t host command`: no shell with job control to resume it).
    private let allowsSuspend: LockedState<Bool>
    init(backend: TestBackend, canSuspend: Bool = true) {
        self.backend = backend
        self.allowsSuspend = LockedState(canSuspend)
    }
    func canSuspend() -> Bool { allowsSuspend.withLock { $0 } }
    func send(_ request: SignalRequest) { pending.withLock { $0.append(request) } }
    func poll() -> SignalRequest? { pending.withLock { $0.isEmpty ? nil : $0.removeFirst() } }
    func stopProcess() { stops.append(backend.callLog) }
}

private struct Model: Sendable, Equatable { var count = 0; var mapped: [String] = [] }
private enum Msg: Sendable { case plus, quit, ctrlZ }

private func counterApp(mapsCtrlZ: Bool) -> App<Model, Msg> {
    App(
        initialModel: Model(),
        update: { model, msg in
            switch msg {
            case .plus: model.count += 1; return []
            case .quit: return [.quit]
            case .ctrlZ: model.mapped.append("ctrlZ"); return []
            }
        },
        view: { model in { frame in frame.writeText("Count: \(model.count) \(model.mapped.joined())", x: 0, y: 0) } },
        mapEvent: { event in
            switch event {
            case .key(.character("+")): return .plus
            case .key(.character("q")): return .quit
            case .key(.character("\u{1A}")): return mapsCtrlZ ? .ctrlZ : nil
            default: return nil
            }
        })
}

private func firstRow(_ backend: TestBackend, width: Int = 20) -> String {
    let buffer = backend.currentBuffer
    return String((0..<width).map { buffer[$0, 0].character }).trimmingCharacters(in: .whitespaces)
}

@Suite("App.run: Ctrl-Z")
struct AppRunSuspendTests {

    private func start(_ app: App<Model, Msg>, backend: TestBackend, signals: any SignalSource, clock: ManualClock) -> Task<String, Never> {
        Task {
            do {
                try await app.run(on: backend, clock: clock, signals: signals)
                return "returned"
            } catch {
                return "threw \(type(of: error))"
            }
        }
    }

    @Test("a suspend request restores the terminal, then stops the process, then sets the terminal up again and redraws everything")
    func suspendSignal() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend)
        let run = start(counterApp(mapsCtrlZ: false), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        await backend.inject(.key(.character("+")))
        #expect(await waitUntil(firstRow(backend) == "Count: 1"))

        signals.send(.suspend)
        await clock.advance(by: .milliseconds(100))
        #expect(await waitUntil(signals.stops.values.count == 1))
        // At the moment the process stops, the terminal is already back to the shell's.
        #expect(signals.stops.values.first == setup + teardown)
        // And it is set up again afterwards.
        #expect(await waitUntil(backend.callLog == setup + teardown + setup))
        // The whole screen is drawn again, from a clear screen, with the model unchanged.
        #expect(await waitUntil(backend.allWrittenOutput.last?.hasPrefix(ANSICodes.clearScreen) == true))
        #expect(firstRow(backend) == "Count: 1")

        await backend.inject(.key(.character("q")))
        #expect(await run.value == "returned")
        #expect(backend.callLog == setup + teardown + setup + teardown)
    }

    @Test("Ctrl-Z typed in raw mode (a 0x1A byte, not a signal) does the same when the app does not map it")
    func ctrlZKey() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend)
        let run = start(counterApp(mapsCtrlZ: false), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        await backend.inject(.key(.character("\u{1A}")))
        #expect(await waitUntil(signals.stops.values.count == 1))
        #expect(signals.stops.values.first == setup + teardown)
        #expect(await waitUntil(backend.callLog == setup + teardown + setup))
        await backend.inject(.key(.character("q")))
        #expect(await run.value == "returned")
    }

    @Test("an app that maps Ctrl-Z itself gets the message and the process is not stopped")
    func appOwnsCtrlZ() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend)
        let run = start(counterApp(mapsCtrlZ: true), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        await backend.inject(.key(.character("\u{1A}")))
        #expect(await waitUntil(firstRow(backend) == "Count: 0 ctrlZ"))
        #expect(signals.stops.values.isEmpty)
        #expect(backend.callLog == setup)
        await backend.inject(.key(.character("q")))
        #expect(await run.value == "returned")
    }

    @Test("a continue signal when this process did not stop itself (it was stopped from outside) redraws everything and touches nothing else")
    func resumeSignal() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend)
        let run = start(counterApp(mapsCtrlZ: false), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        signals.send(.resume)
        await clock.advance(by: .milliseconds(100))
        #expect(await waitUntil(backend.allWrittenOutput.last?.hasPrefix(ANSICodes.clearScreen) == true))
        #expect(signals.stops.values.isEmpty)
        #expect(backend.callLog == setup)
        await backend.inject(.key(.character("q")))
        #expect(await run.value == "returned")
    }

    @Test("if raw mode cannot be entered again after the stop, the run ends with that error and the terminal stays restored")
    func resumeRefused() async {
        let backend = FlakyRawBackend(failFrom: 2)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend.inner)
        let run = Task { () -> String in
            do {
                try await counterApp(mapsCtrlZ: false).run(on: backend, clock: clock, signals: signals)
                return "returned"
            } catch {
                return "threw \(type(of: error))"
            }
        }
        #expect(await waitUntil(backend.inner.renderHistory.count == 1))
        signals.send(.suspend)
        await clock.advance(by: .milliseconds(100))
        #expect(await run.value == "threw Refused")
        #expect(backend.inner.callLog == setup + teardown)
    }

    @Test("where the process cannot be suspended, Ctrl-Z and a suspend signal are ignored: nothing is torn down, redrawn or stopped")
    func cannotSuspend() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend, canSuspend: false)
        let run = start(counterApp(mapsCtrlZ: false), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        let writes = backend.allWrittenOutput.count

        await backend.inject(.key(.character("\u{1A}")))
        signals.send(.suspend)
        await clock.advance(by: .milliseconds(100))
        // The app is still alive and answering: a key afterwards is handled and drawn.
        await backend.inject(.key(.character("+")))
        #expect(await waitUntil(firstRow(backend) == "Count: 1"))

        #expect(signals.stops.values.isEmpty)
        #expect(backend.callLog == setup)                                  // the terminal was never put back
        #expect(backend.allWrittenOutput.count == writes + 1)              // one write since: the frame for the '+', no redraw from clear
        #expect(backend.allWrittenOutput.last?.hasPrefix(ANSICodes.clearScreen) == false)
        await backend.inject(.key(.character("q")))
        #expect(await run.value == "returned")
    }

    @Test("a quit signal still works after a suspend and resume")
    func quitAfterResume() async {
        let backend = TestBackend(width: 20, height: 3)
        let clock = ManualClock()
        let signals = StoppingSignals(backend: backend)
        let run = start(counterApp(mapsCtrlZ: false), backend: backend, signals: signals, clock: clock)
        #expect(await waitUntil(backend.renderHistory.count == 1))
        signals.send(.suspend)
        await clock.advance(by: .milliseconds(100))
        #expect(await waitUntil(backend.callLog == setup + teardown + setup))
        signals.send(.quit)
        await clock.advance(by: .milliseconds(100))
        #expect(await run.value == "returned")
        #expect(backend.callLog == setup + teardown + setup + teardown)
    }
}
