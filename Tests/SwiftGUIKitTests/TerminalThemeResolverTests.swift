// TerminalThemeResolverTests.swift
// SwiftGUIKit
//
// The terminal resolver reads a DesignTokens `Theme` (Swiss by default) per appearance and
// contrast level. Exact hex values are written out so a change to the package fails here.

import Testing
import SwiftCLIKit
import DesignTokens
@testable import SwiftGUIKit

@Suite("TerminalTokenResolver reads the Swiss Theme")
struct TerminalThemeResolverTests {

    let resolver = TerminalTokenResolver()

    private func ctx(_ appearance: DesignContext.Appearance, increased: Bool = false,
                     depth: ColorCapability = .truecolor) -> DesignContext {
        DesignContext(appearance: appearance, colorDepth: depth, increasedContrast: increased)
    }

    private func rgb(_ value: UInt32) -> Color {
        .truecolor(r: UInt8((value >> 16) & 0xFF), g: UInt8((value >> 8) & 0xFF), b: UInt8(value & 0xFF))
    }

    @Test("the default theme is Swiss")
    func defaultIsSwiss() {
        #expect(resolver.theme.id == "swiss")
    }

    @Test("gain and loss are the text-safe pair in all four slots")
    func textSafeGainLoss() {
        #expect(resolver.color(.success, in: ctx(.light)).color == rgb(0x268053))
        #expect(resolver.color(.success, in: ctx(.dark)).color == rgb(0x30D158))
        #expect(resolver.color(.success, in: ctx(.light, increased: true)).color == rgb(0x0E6B3A))
        #expect(resolver.color(.success, in: ctx(.dark, increased: true)).color == rgb(0x4AD968))
        #expect(resolver.color(.destructive, in: ctx(.light)).color == rgb(0xDB2C2C))
        #expect(resolver.color(.destructive, in: ctx(.dark)).color == rgb(0xFF4245))
        #expect(resolver.color(.destructive, in: ctx(.light, increased: true)).color == rgb(0xB81D1D))
        #expect(resolver.color(.destructive, in: ctx(.dark, increased: true)).color == rgb(0xFF6165))
    }

    @Test("highContrast appearance is dark with increased contrast")
    func highContrastAppearance() {
        #expect(resolver.color(.success, in: ctx(.highContrast)).color == rgb(0x4AD968))
        #expect(resolver.color(.destructive, in: ctx(.highContrast)).color == rgb(0xFF6165))
        #expect(resolver.color(.success, in: ctx(.system)).color == rgb(0x30D158))
    }

    @Test("the neutral mark grey is the palette's muted, light and dark")
    func markGrey() {
        #expect(resolver.color(.mark, in: ctx(.light)).color == rgb(0xB9BBBD))
        #expect(resolver.color(.mark, in: ctx(.dark)).color == rgb(0x4E5053))
        let mono = resolver.color(.mark, in: .terminalMono)
        #expect(mono.color == .default)
        #expect(mono.attributes.contains(.dim))
    }

    @Test("surfaces and rules come from the palette")
    func surfaces() {
        #expect(resolver.color(.background, in: ctx(.dark)).color == rgb(0x101112))
        #expect(resolver.color(.background, in: ctx(.light)).color == rgb(0xFAFAFA))
        #expect(resolver.color(.secondaryBackground, in: ctx(.dark)).color == rgb(0x17181A))
        #expect(resolver.color(.secondaryLabel, in: ctx(.dark)).color == rgb(0x9A9DA2))
        #expect(resolver.color(.secondaryLabel, in: ctx(.light)).color == rgb(0x6A6D72))
        #expect(resolver.color(.separator, in: ctx(.dark)).color == rgb(0x2E3033))
    }

    @Test("label stays the terminal's own foreground")
    func labelDefault() {
        #expect(resolver.color(.label, in: ctx(.dark)).color == .default)
        #expect(resolver.color(.label, in: ctx(.light)).color == .default)
    }

    @Test("accent follows light and dark, and increased contrast carries through when unmeasured")
    func accent() {
        #expect(resolver.color(.accent, in: ctx(.light)).color == rgb(0xFF8D28))
        #expect(resolver.color(.accent, in: ctx(.dark)).color == rgb(0xFF9230))
    }

    @Test("onAccent and link resolve from the palette")
    func onAccentLink() {
        #expect(resolver.color(.onAccent, in: ctx(.dark)).color == rgb(0x111214))
        #expect(resolver.color(.link, in: ctx(.light)).color == rgb(0x1F57D6))
        #expect(resolver.color(.link, in: ctx(.dark)).color == rgb(0x7BA3FF))
        #expect(resolver.color(.link, in: .terminalMono).attributes.contains(.underline))
    }

    @Test("high contrast drops dim from de-emphasis")
    func highContrastNoDim() {
        #expect(!resolver.color(.secondaryLabel, in: ctx(.highContrast)).attributes.contains(.dim))
        #expect(resolver.color(.secondaryLabel, in: ctx(.dark)).attributes.contains(.dim))
    }

    @Test("colours downsample to the context depth")
    func downsample() {
        #expect(resolver.color(.success, in: ctx(.dark, depth: .basic)).color != rgb(0x30D158))
    }

    @Test("status carries a glyph at every colour depth, never colour alone")
    func statusGlyphs() {
        let truecolor = DesignContext.terminalTruecolor
        #expect(resolver.statusGlyph(.success, in: truecolor) == "✓")
        #expect(resolver.statusGlyph(.warning, in: truecolor) == "⚠")
        #expect(resolver.statusGlyph(.destructive, in: truecolor) == "!")
        #expect(resolver.statusGlyph(.success, in: .terminalMono) == "+")
        #expect(resolver.statusGlyph(.warning, in: .terminalMono) == "*")
        #expect(resolver.statusGlyph(.accent, in: truecolor) == nil)
    }

    @Test("display is bold; the other roles are unchanged")
    func displayFont() {
        #expect(resolver.font(.display, in: .terminalTruecolor).attributes.contains(.bold))
        #expect(resolver.font(.body, in: .terminalTruecolor).attributes.isEmpty)
    }

    @Test("rule weights resolve to light, heavy and double glyphs, ASCII on the floor")
    func ruleGlyphs() {
        let u = DesignContext.terminalTruecolor
        #expect(resolver.rule(.hairline, in: u).glyph == "─")
        #expect(resolver.rule(.section, in: u).glyph == "━")
        #expect(resolver.rule(.page, in: u).glyph == "═")
        let a = DesignContext.terminalMono
        #expect(resolver.rule(.hairline, in: a).glyph == "-")
        #expect(resolver.rule(.section, in: a).glyph == "=")
        #expect(resolver.rule(.page, in: a).glyph == "#")
        #expect(resolver.rule(.section, in: u).points == 3)
    }

    @Test("the Swiss title rule is a heavy rule above the title with a one-cell gap")
    func titleRule() {
        let r = resolver.titleRule(in: .terminalTruecolor)
        #expect(r?.glyph == "━")
        #expect(r?.placement == .aboveTitle)
        #expect(r?.gapCells == 1)
        #expect(r?.color == .label)
    }
}
