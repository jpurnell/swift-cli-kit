// BuildingACounterExampleTests.swift
// SwiftCLIKit: the "Test it without a terminal" block of the DocC article BuildingACounter, run as written against the counter the
// article builds (Snippets/CounterApp.swift is compiled with the package; a snippet is an executable, so the app is repeated here).

import Testing
@testable import SwiftCLIKit

private struct Model: Sendable { var count = 0; var seconds = 0 }
private enum Message: Sendable { case increment, decrement, tick, quit }

private let app = App<Model, Message>(
    initialModel: Model(),
    update: { model, message in
        switch message {
        case .increment: model.count += 1; return [.none]
        case .decrement: model.count -= 1; return [.none]
        case .tick: model.seconds += 1; return [.none]
        case .quit: return [.quit]
        }
    },
    view: { model in
        { frame in
            frame.writeText("Count: \(model.count)", x: 0, y: 0)
            frame.writeText("Seconds: \(model.seconds)", x: 0, y: 1)
        }
    },
    subscriptions: { _ in [.timer(key: "clock", every: .seconds(1)) { .tick }] },
    mapEvent: { event in
        guard case .key(let key) = event else { return nil }
        switch key {
        case .character("+"): return .increment
        case .character("-"): return .decrement
        case .character("q"): return .quit
        default: return nil
        }
    })

private func row(_ buffer: CellBuffer, _ y: Int) -> String {
    String((0..<20).map { buffer[$0, y].character }).trimmingCharacters(in: .whitespaces)
}

@Suite("The counter article's test")
struct BuildingACounterExampleTests {

    @Test("a key press and a second of virtual time change what is drawn, and q ends the run")
    func article() async throws {
        let backend = TestBackend(width: 20, height: 2)
        let clock = ManualClock()
        let running = Task { try await app.run(on: backend, clock: clock) }
        #expect(await waitUntil(backend.renderHistory.count == 1))

        await backend.inject(.key(.character("+")))
        #expect(await waitUntil(row(backend.currentBuffer, 0) == "Count: 1"))
        await clock.advance(by: .seconds(1))
        #expect(await waitUntil(row(backend.currentBuffer, 1) == "Seconds: 1"))
        await backend.inject(.key(.character("q")))
        try await running.value
        #expect(backend.callLog.last == "disableRawMode")
    }
}
