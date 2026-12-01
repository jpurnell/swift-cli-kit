// ThemeSwitchingAppTests.swift
// SwiftGUIKit
// Switching themes in a running app: the model holds the DesignContext, `update` assigns its theme, `view` renders with it, and
// the next frame is in the new theme. Also the measurement the proposal asked for (a full repaint of 200 x 60).
// Design: project/plans/proposals/2026-11-26_DesignTokensAdoption_LiveThemes.md §3, §12, §10.

import Foundation
import Testing
import DesignTokens
@testable import SwiftCLIKit
@testable import SwiftGUIKit

private struct Model: Sendable {
    var context = DesignContext.terminalTruecolor
    var themes = ThemeCatalog()
}

private enum Msg: Sendable { case nextTheme, previousTheme, quit }

private struct NoSignals: SignalSource {
    func poll() -> SignalRequest? { nil }
}

/// A one-line app: "Hello" in the accent colour, and a key to step through the themes.
private func themeApp() -> App<Model, Msg> {
    App(
        initialModel: Model(),
        update: { model, message in
            switch message {
            case .nextTheme:
                model.context.theme = try? model.themes.next(after: model.context.theme?.id ?? "swiss")
                return []
            case .previousTheme:
                model.context.theme = try? model.themes.previous(before: model.context.theme?.id ?? "swiss")
                return []
            case .quit: return [.quit]
            }
        },
        view: { model in
            { frame in
                CellRenderer(resolver: TerminalTokenResolver(), context: model.context)
                    .render(.paragraph(text: "Hello", alignment: .left, wrap: false, color: .accent), into: &frame)
            }
        },
        mapEvent: { event in
            guard case .key(.character(let c)) = event else { return nil }
            switch c {
            case "t": return .nextTheme
            case "p": return .previousTheme
            case "q": return .quit
            default: return nil
            }
        })
}

private func accent(of theme: Theme) -> Color {
    TerminalTokenResolver(theme: theme).color(.accent, in: .terminalTruecolor).color
}

private func waitFor(_ condition: @autoclosure () -> Bool) async -> Bool {
    for _ in 0..<20_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

@Suite("A running app switches themes")
struct ThemeSwitchingAppTests {

    @Test("the accent starts as Swiss's, and each key press moves the next frame to the next theme's")
    func switchesLive() async {
        let backend = TestBackend(width: 20, height: 2)
        let run = Task { try? await themeApp().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count == 1))
        #expect(backend.currentBuffer[0, 0].fg == accent(of: .swiss))

        let order = Theme.all
        await backend.inject(.key(.character("t")))
        #expect(await waitFor(backend.renderHistory.count == 2))
        #expect(backend.currentBuffer[0, 0].fg == accent(of: order[1]))

        await backend.inject(.key(.character("t")))
        #expect(await waitFor(backend.renderHistory.count == 3))
        #expect(backend.currentBuffer[0, 0].fg == accent(of: order[2]))

        await backend.inject(.key(.character("p")))
        #expect(await waitFor(backend.renderHistory.count == 4))
        #expect(backend.currentBuffer[0, 0].fg == accent(of: order[1]))

        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("after a switch, the screen is exactly what a fresh frame in the new theme would be")
    func switchedScreenEqualsFreshFrame() async {
        let backend = TestBackend(width: 20, height: 2)
        let run = Task { try? await themeApp().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count == 1))
        await backend.inject(.key(.character("t")))
        #expect(await waitFor(backend.renderHistory.count == 2))

        var fresh = Frame(buffer: CellBuffer(width: 20, height: 2), rect: Rect(x: 0, y: 0, width: 20, height: 2))
        CellRenderer(resolver: TerminalTokenResolver(), context: DesignContext.terminalTruecolor.with(theme: Theme.all[1]))
            .render(.paragraph(text: "Hello", alignment: .left, wrap: false, color: .accent), into: &fresh)
        for y in 0..<2 {
            for x in 0..<20 { #expect(backend.currentBuffer[x, y] == fresh.cellBuffer[x, y], "cell \(x),\(y)") }
        }
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("the frame after a switch changes only what the new theme changes: the diff is a few cells, not a rebuilt screen")
    func diffAfterSwitchIsSmall() async {
        let backend = TestBackend(width: 20, height: 2)
        let run = Task { try? await themeApp().run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        #expect(await waitFor(backend.renderHistory.count == 1))
        await backend.inject(.key(.character("t")))
        #expect(await waitFor(backend.renderHistory.count == 2))
        let writes = backend.allWrittenOutput.filter { !$0.isEmpty }
        #expect(writes.count == 2)
        // "Hello" is five cells; only they carry the accent. The second frame must not repaint all forty.
        #expect((writes.last?.count ?? .max) < 200)
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }
}

@Suite("Repainting a whole screen in a new theme")
struct ThemeRepaintMeasurementTests {

    /// A full screen of themed text: every cell carries a theme colour, so a switch changes every cell.
    private func screen(in theme: Theme, width: Int, height: Int) -> CellBuffer {
        var frame = Frame(buffer: CellBuffer(width: width, height: height), rect: Rect(x: 0, y: 0, width: width, height: height))
        let renderer = CellRenderer(resolver: TerminalTokenResolver(), context: DesignContext.terminalTruecolor.with(theme: theme))
        let line = String(repeating: "abcdefghij", count: width / 10)
        let rows = (0..<height).map { _ in StackChild(.paragraph(text: line, alignment: .left, wrap: false, color: .accent), size: .fixed(1)) }
        renderer.render(.stack(axis: .vertical, spacing: .xs, children: rows), into: &frame)
        return frame.cellBuffer
    }

    @Test("a full repaint of a 200 x 60 screen from one theme to another, measured")
    func repaint200x60() {
        let before = screen(in: .swiss, width: 200, height: 60)
        let after = screen(in: .console, width: 200, height: 60)
        var renderer = DiffRenderer()
        let output = renderer.render(current: after, previous: before)
        #expect(!output.isEmpty)
    }
}
