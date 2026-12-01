// TerminalColorsGuideExampleTests.swift
// SwiftGUIKit
// The worked example in Documentation/TerminalColorsGuide.md, kept here so the guide shows code that compiles and behaves as its
// prose says (including: the first frame is already fitted). If this file changes, change the guide to match.

import Testing
import DesignTokens
@testable import SwiftCLIKit
@testable import SwiftGUIKit

// MARK: - The guide's app, verbatim

private struct Model: Sendable {
    var context = DesignContext.terminalTruecolor
}

private enum Message: Sendable {
    case terminalColors(TerminalColors)
    case quit
}

private let app = App<Model, Message>(
    initialModel: Model(),
    update: { model, message in
        switch message {
        case .terminalColors(let colors):
            // Keep what the terminal told us in the context; the resolver fits the accent to its real background.
            model.context.terminalColors = colors
            return []
        case .quit:
            return [.quit]
        }
    },
    view: { model in
        { frame in
            CellRenderer(resolver: TerminalTokenResolver(), context: model.context)
                .render(.paragraph(text: "Hello", alignment: .left, wrap: false, color: .accent), into: &frame)
        }
    },
    mapEvent: { event in
        switch event {
        case .terminalColors(let colors): return .terminalColors(colors)   // at start, and whenever the terminal reports a change
        case .key(.character("q")): return .quit
        default: return nil
        }
    }
)

private struct NoSignals: SignalSource {
    func poll() -> SignalRequest? { nil }
}

@Suite("The guide's terminal colours app")
struct TerminalColorsGuideExampleTests {

    @Test("on a light terminal the very first frame's accent is already the fitted one, and reads at 3:1")
    func firstFrameIsFitted() async throws {
        let white = TerminalRGB(r: 255, g: 255, b: 255)
        let backend = TestBackend(width: 20, height: 2)
        backend.terminalColors = TerminalColors(background: white, foreground: nil, isDark: false, confidence: .queried)
        let run = Task { try? await app.run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        for _ in 0..<20_000 where backend.renderHistory.isEmpty { await Task.yield() }
        let first = try #require(backend.renderHistory.first)

        // The expected colour is read from the theme and the fit, as the resolver does: never typed.
        let swiss = Theme.swiss.palette.accent.value(in: .dark, increasedContrast: false).rgb
        let accent = TerminalRGB(r: swiss.red, g: swiss.green, b: swiss.blue)
        let fitted = try #require(ContrastFit.fit(accent, against: white, target: 3.0))
        #expect(first[0, 0].character == "H")
        #expect(first[0, 0].fg == Color.truecolor(r: fitted.r, g: fitted.g, b: fitted.b))
        #expect(ContrastFit.contrastRatio(fitted, white) >= 3.0)

        await backend.inject(.key(.character("q")))
        _ = await run.value
    }

    @Test("with nothing detected the accent is the theme's, unfitted")
    func nothingDetected() async throws {
        let backend = TestBackend(width: 20, height: 2)
        let run = Task { try? await app.run(on: backend, clock: ManualClock(), signals: NoSignals()) }
        for _ in 0..<20_000 where backend.renderHistory.isEmpty { await Task.yield() }
        let first = try #require(backend.renderHistory.first)
        let swiss = Theme.swiss.palette.accent.value(in: .dark, increasedContrast: false).rgb
        #expect(first[0, 0].fg == Color.truecolor(r: swiss.red, g: swiss.green, b: swiss.blue))
        await backend.inject(.key(.character("q")))
        _ = await run.value
    }
}
