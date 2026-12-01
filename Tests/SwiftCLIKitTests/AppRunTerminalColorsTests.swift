// AppRunTerminalColorsTests.swift
// SwiftCLIKit
// The terminal's colours reach the app as an event: detected once before the first frame, and again when they change (RED first).
// Also: mouse input reaches mapEvent as Event.mouse. Design: 2026-11-26_TerminalColorDetection_Phases2to5.md §4, §10.

import Foundation
import Testing
@testable import SwiftCLIKit

private struct Model: Sendable, Equatable {
    var seen: [String] = []
}

private enum Msg: Sendable, Equatable {
    case colors(String)
    case mouse
    case quit
}

private func describe(_ c: TerminalColors) -> String {
    "\(c.isDark ? "dark" : "light") \(c.confidence) \(c.background?.hex ?? "-")"
}

private func app() -> App<Model, Msg> {
    App(
        initialModel: Model(),
        update: { model, msg in
            switch msg {
            case .colors(let text): model.seen.append(text); return []
            case .mouse: model.seen.append("mouse"); return []
            case .quit: return [.quit]
            }
        },
        view: { model in { frame in frame.writeText(model.seen.joined(separator: ","), x: 0, y: 0) } },
        mapEvent: { event in
            switch event {
            case .terminalColors(let c): return .colors(describe(c))
            case .mouse: return .mouse
            case .key(.character("q")): return .quit
            default: return nil
            }
        })
}

private struct NoSignals: SignalSource {
    func poll() -> SignalRequest? { nil }
}

private func row(_ buffer: CellBuffer, width: Int) -> String {
    String((0..<width).map { buffer[$0, 0].character }).trimmingCharacters(in: .whitespaces)
}

private func waitFor(_ condition: @autoclosure () -> Bool) async -> Bool {
    for _ in 0..<20_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

private let light = TerminalColors(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: TerminalRGB(r: 0, g: 0, b: 0),
                                   isDark: false, confidence: .queried)
private let dark = TerminalColors(background: TerminalRGB(r: 0, g: 0, b: 0), foreground: nil, isDark: true, confidence: .queried)

@Suite("App.run: terminal colours")
struct AppRunTerminalColorsTests {

    @Test("colours detected at start reach the app before the first frame is drawn, so that frame is already fitted")
    func detectedBeforeFirstFrame() async {
        let backend = TestBackend(width: 40, height: 2)
        backend.terminalColors = light
        let run = Task { try? await app().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count >= 1))
        #expect(row(backend.renderHistory[0], width: 40) == "light queried #FFFFFF")
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("a backend that detects nothing sends no colours event, and the first frame is empty of them")
    func nothingDetected() async {
        let backend = TestBackend(width: 40, height: 2)
        let run = Task { try? await app().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count >= 1))
        #expect(row(backend.renderHistory[0], width: 40) == "")
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("a later change is an event too, and is drawn")
    func laterChange() async {
        let backend = TestBackend(width: 60, height: 2)
        backend.terminalColors = light
        let run = Task { try? await app().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count == 1))
        backend.changeTerminalColors(dark)
        #expect(await waitFor(backend.renderHistory.count == 2))
        #expect(row(backend.currentBuffer, width: 60) == "light queried #FFFFFF,dark queried #000000")
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("detection is before the key pump: a key already waiting is handled after the colours, never before")
    func colorsBeforeKeys() async {
        let backend = TestBackend(width: 60, height: 2)
        backend.terminalColors = light
        await backend.inject(.key(.character("q")))   // waiting before the app starts
        let run = Task { try? await app().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        _ = await run.value
        #expect(row(backend.renderHistory[0], width: 60) == "light queried #FFFFFF")
    }

    @Test("mouse input arrives at mapEvent as Event.mouse, not as a key")
    func mouseIsAMouseEvent() async {
        let backend = TestBackend(width: 40, height: 2)
        let run = Task { try? await app().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count >= 1))
        let click = MouseEvent(button: .left, column: 3, row: 1)
        await backend.inject(.key(.mouse(click)))
        #expect(await waitFor(backend.renderHistory.count >= 2))
        #expect(row(backend.currentBuffer, width: 40) == "mouse")
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }
}
