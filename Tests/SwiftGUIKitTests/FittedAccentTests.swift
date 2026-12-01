// FittedAccentTests.swift
// SwiftGUIKit
// Fitting the accent to the terminal's real background (RED first). The expectation is read from ContrastFit and the contrast
// ratio, never typed. Design: project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md §4, §10.

import Testing
import DesignTokens
@testable import SwiftCLIKit
@testable import SwiftGUIKit

private let white = TerminalRGB(r: 255, g: 255, b: 255)
private let black = TerminalRGB(r: 0, g: 0, b: 0)
private let midGrey = TerminalRGB(r: 128, g: 128, b: 128)

private func colors(background: TerminalRGB?, foreground: TerminalRGB? = nil, isDark: Bool = false) -> TerminalColors {
    TerminalColors(background: background, foreground: foreground, isDark: isDark, confidence: .queried)
}

/// The theme's accent for a context, as the resolver would use it before any fitting.
private func unfittedAccent(_ theme: Theme, _ ctx: DesignContext) -> TerminalRGB {
    let rgb = theme.palette.accent.value(in: ctx.usesLightValues ? .light : .dark, increasedContrast: ctx.wantsIncreasedContrast).rgb
    return TerminalRGB(r: rgb.red, g: rgb.green, b: rgb.blue)
}

private func rgb(of color: Color) -> TerminalRGB? {
    if case .truecolor(let r, let g, let b) = color { return TerminalRGB(r: r, g: g, b: b) }
    return nil
}

@Suite("DesignContext.terminalColors")
struct DesignContextTerminalColorsTests {

    @Test("a context knows no terminal colours until it is given them, and stays small")
    func defaults() {
        #expect(DesignContext().terminalColors == nil)
        #expect(MemoryLayout<DesignContext>.size <= 64, "\(MemoryLayout<DesignContext>.size) bytes")
    }

    @Test("contexts compare equal when their terminal colours do")
    func equality() {
        var a = DesignContext()
        var b = DesignContext()
        a.terminalColors = colors(background: white)
        b.terminalColors = colors(background: white)
        #expect(a == b)
        b.terminalColors = colors(background: black, isDark: true)
        #expect(a != b)
    }
}

@Suite("TerminalTokenResolver fits the accent to the terminal's background")
struct FittedAccentTests {

    private let resolver = TerminalTokenResolver()

    private func ctx(_ background: TerminalRGB?, depth: ColorCapability = .truecolor, appearance: DesignContext.Appearance = .dark) -> DesignContext {
        var c = DesignContext(appearance: appearance, colorDepth: depth)
        c.terminalColors = background.map { colors(background: $0) }
        return c
    }

    @Test("with no terminal colours the accent is exactly what it was before this existed")
    func unchangedWithoutColors() {
        for appearance in [DesignContext.Appearance.dark, .light, .highContrast] {
            let plain = DesignContext(appearance: appearance)
            #expect(resolver.color(.accent, in: plain) == resolver.color(.accent, in: ctx(nil, appearance: appearance)))
        }
    }

    @Test("an accent that already reads on the background is left alone")
    func alreadyReadable() {
        let c = ctx(black)
        let accent = unfittedAccent(.swiss, c)
        #expect(ColorMath.contrastRatio(accent, black) >= 3.0)
        #expect(rgb(of: resolver.color(.accent, in: c).color) == accent)
    }

    @Test("an accent that does not read on a light background is the fitted one, and reaches the contrast target")
    func fittedOnWhite() throws {
        let c = ctx(white)   // a dark-appearance accent on a white terminal: the case the proposal measured at about 2.2:1
        let accent = unfittedAccent(.swiss, c)
        let expected = try #require(ContrastFit.fit(accent, against: white, target: 3.0))
        let resolved = try #require(rgb(of: resolver.color(.accent, in: c).color))
        #expect(resolved == expected)
        #expect(ColorMath.contrastRatio(resolved, white) >= 3.0)
        #expect(resolved != accent || ColorMath.contrastRatio(accent, white) >= 3.0)
    }

    @Test("when no colour of the accent's hue can reach the target, the accent falls back to the default colour, bold")
    func nothingFits() {
        // Mid-grey is the background no hue reaches 3:1 against; check that premise from the fit itself.
        let c = ctx(midGrey)
        let accent = unfittedAccent(.swiss, c)
        guard ContrastFit.fit(accent, against: midGrey, target: 3.0) == nil else {
            Issue.record("premise: the Swiss accent was expected to be unfittable against mid-grey")
            return
        }
        let resolved = resolver.color(.accent, in: c)
        #expect(resolved.color == .default)
        #expect(resolved.attributes.contains(.bold))
    }

    @Test("the fitted colour is downsampled to the context's depth like any other")
    func downsampled() throws {
        let c = ctx(white, depth: .extended)
        let accent = unfittedAccent(.swiss, c)
        let fitted = try #require(ContrastFit.fit(accent, against: white, target: 3.0))
        #expect(resolver.color(.accent, in: c).color == Color.truecolor(r: fitted.r, g: fitted.g, b: fitted.b).downsampled(to: .extended))
    }

    @Test("the mono floor ignores the terminal's colours entirely")
    func monoUnaffected() {
        var mono = DesignContext.terminalMono
        let before = resolver.color(.accent, in: mono)
        mono.terminalColors = colors(background: white)
        #expect(resolver.color(.accent, in: mono) == before)
    }

    @Test("only the accent is fitted: every other role resolves as it did")
    func otherRolesUnchanged() {
        let plain = DesignContext(appearance: .dark)
        let fitted = ctx(white)
        for role in GUIColorRole.allCases where role != .accent {
            #expect(resolver.color(role, in: fitted) == resolver.color(role, in: plain), "\(role)")
        }
    }

    @Test("a context's theme and its terminal colours work together: the theme's accent is the one fitted")
    func withTheme() throws {
        for theme in [Theme.house, .platinum, .console] {
            var c = ctx(white).with(theme: theme)
            c.terminalColors = colors(background: white)
            let accent = unfittedAccent(theme, c)
            if let expected = ContrastFit.fit(accent, against: white, target: 3.0) {
                #expect(rgb(of: resolver.color(.accent, in: c).color) == expected, "\(theme.id)")
            } else {
                #expect(resolver.color(.accent, in: c).color == .default, "\(theme.id)")
            }
        }
    }

    @Test("the status glyph is still given at every depth: colour alone never carries meaning")
    func statusGlyphStillGiven() {
        var c = ctx(white)
        c.terminalColors = colors(background: white, foreground: TerminalRGB(r: 0, g: 0x80, b: 0))
        #expect(resolver.statusGlyph(.success, in: c) == resolver.statusGlyph(.success, in: ctx(white)))
        #expect(resolver.statusGlyph(.warning, in: c) == resolver.statusGlyph(.warning, in: ctx(white)))
        #expect(resolver.statusGlyph(.destructive, in: c) == resolver.statusGlyph(.destructive, in: ctx(white)))
    }
}
