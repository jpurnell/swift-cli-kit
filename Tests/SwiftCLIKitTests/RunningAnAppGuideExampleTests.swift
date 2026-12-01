// RunningAnAppGuideExampleTests.swift
// SwiftCLIKit
// The worked example in Documentation/RunningAnAppGuide.md, kept here so the guide shows code that compiles and behaves as its
// prose says. If this file changes, change the guide to match.

import Testing
@testable import SwiftCLIKit

// MARK: - The guide's app, verbatim

private struct Model: Sendable {
    var count = 0
    var seconds = 0
}

private enum Message: Sendable {
    case increment, decrement, tick, quit
}

private let app = App<Model, Message>(
    initialModel: Model(),
    update: { model, message in
        switch message {
        case .increment: model.count += 1; return [.none]
        case .decrement: model.count -= 1; return [.none]
        case .tick:      model.seconds += 1; return [.none]
        case .quit:      return [.quit]
        }
    },
    view: { model in
        { frame in
            frame.writeText("Count: \(model.count)", x: 0, y: 0)
            frame.writeText("Seconds: \(model.seconds)", x: 0, y: 1)
        }
    },
    // A one-second timer, for as long as the model asks for it. The key is what identifies it.
    subscriptions: { _ in [.timer(key: "clock", every: .seconds(1)) { .tick }] },
    mapEvent: { event in
        guard case .key(let key) = event else { return nil }
        switch key {
        case .character("+"): return .increment
        case .character("-"): return .decrement
        case .character("q"): return .quit
        default: return nil
        }
    }
)

private func row(_ buffer: CellBuffer, _ y: Int, width: Int) -> String {
    String((0..<width).map { buffer[$0, y].character }).trimmingCharacters(in: .whitespaces)
}

@Suite("The guide's counter app")
struct RunningAnAppGuideExampleTests {

    @Test("the guide's test: +, three seconds, q leaves Count: 1 and Seconds: 3, with the terminal set up and undone")
    func theGuidesTest() async throws {
        let backend = TestBackend(width: 20, height: 2)
        let clock = ManualClock()
        let running = Task { try await app.run(on: backend, clock: clock, signals: NoSignals()) }

        await backend.inject(.key(.character("+")))
        #expect(await waitUntil(backend.renderHistory.count == 2))
        for second in 1...3 {
            await clock.advance(by: .seconds(1))
            #expect(await waitUntil(row(backend.currentBuffer, 1, width: 20) == "Seconds: \(second)"))
        }
        await backend.inject(.key(.character("q")))
        try await running.value

        #expect(backend.currentBuffer[0, 0].character == "C")
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: 1")
        #expect(backend.callLog == [
            "enableRawMode", "enterAlternateScreen", "hideCursor", "showCursor", "leaveAlternateScreen", "disableRawMode",
        ])
    }

    @Test("- takes the count down, and an unmapped key does nothing")
    func decrement() async throws {
        let backend = TestBackend(width: 20, height: 2)
        let running = Task { try await app.run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        await backend.inject(.key(.character("-")))
        await backend.inject(.key(.character("z")))
        await backend.inject(.key(.character("q")))
        try await running.value
        #expect(row(backend.currentBuffer, 0, width: 20) == "Count: -1")
    }
}

/// No signals: this test is about the app, not the OS.
private struct NoSignals: SignalSource {
    func poll() -> SignalRequest? { nil }
}
