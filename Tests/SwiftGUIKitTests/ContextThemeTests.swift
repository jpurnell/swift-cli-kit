// ContextThemeTests.swift
// SwiftGUIKit
// The theme lives in the DesignContext, so switching it is an assignment (RED first). Expected values are read from the themes and
// from a resolver built for that theme, never typed. Design: 2026-11-26_DesignTokensAdoption_LiveThemes.md §3, §4, §10.

import Testing
import DesignTokens
import SwiftCLIKit
@testable import SwiftGUIKit

@Suite("DesignContext.theme")
struct DesignContextThemeTests {

    @Test("a context has no theme of its own until one is set, which means the resolver's")
    func defaultsToNil() {
        #expect(DesignContext().theme == nil)
        #expect(DesignContext.terminalTruecolor.theme == nil)
    }

    @Test("with(theme:) returns a copy with the theme set and leaves the original alone")
    func withTheme() {
        let original = DesignContext(appearance: .light, colorDepth: .extended)
        let themed = original.with(theme: .platinum)
        #expect(themed.theme == .platinum)
        #expect(original.theme == nil)
        #expect(themed.appearance == .light)
        #expect(themed.colorDepth == .extended)
    }

    @Test("contexts compare equal when everything, theme included, is equal")
    func equality() {
        #expect(DesignContext().with(theme: .swiss) == DesignContext().with(theme: .swiss))
        #expect(DesignContext().with(theme: .swiss) != DesignContext().with(theme: .house))
        #expect(DesignContext().with(theme: .swiss) != DesignContext())
    }

    @Test("a context stays small, because it is passed by value down recursive renderers")
    func staysSmall() {
        // A Theme is about 3.5 KB inline. Stored inline it made DesignContext ~3.5 KB, and the dashboard's tests crashed with a stack
        // overflow (SIGBUS) on the small stacks of concurrent test threads. The theme is held behind a reference instead.
        #expect(MemoryLayout<DesignContext>.size <= 64, "\(MemoryLayout<DesignContext>.size) bytes")
    }

    @Test("setting the theme on a copy does not change the original, even though they share a reference")
    func copiesAreIndependent() {
        let a = DesignContext().with(theme: .swiss)
        var b = a
        b.theme = .house
        #expect(a.theme == .swiss)
        #expect(b.theme == .house)
        b.theme = nil
        #expect(b.theme == nil)
        #expect(a.theme == .swiss)
    }

    @Test("an existing call that gives no theme still compiles and means no theme")
    func sourceCompatible() {
        let ctx = DesignContext(appearance: .dark, density: .regular, colorDepth: .basic, glyphCapability: .ascii,
                                pointer: .mouse, hasHover: true, reduceMotion: true, surface: .ssh, increasedContrast: true)
        #expect(ctx.theme == nil)
    }
}

@Suite("TerminalTokenResolver reads the context's theme")
struct TerminalResolverContextThemeTests {

    private let contexts: [DesignContext] = [
        DesignContext(appearance: .dark, colorDepth: .truecolor),
        DesignContext(appearance: .light, colorDepth: .truecolor),
        DesignContext(appearance: .highContrast, colorDepth: .truecolor),
        DesignContext(appearance: .dark, colorDepth: .extended),
        DesignContext(appearance: .light, colorDepth: .basic),
        DesignContext(appearance: .dark, colorDepth: .none, glyphCapability: .ascii),
    ]

    @Test("for every theme, role and context: the context's theme resolves as a resolver built for that theme does")
    func contextThemeEqualsResolverTheme() {
        let plain = TerminalTokenResolver()   // Swiss: the context must override it
        for theme in Theme.all {
            let built = TerminalTokenResolver(theme: theme)
            for ctx in contexts {
                for role in GUIColorRole.allCases {
                    #expect(plain.color(role, in: ctx.with(theme: theme)) == built.color(role, in: ctx),
                            "\(theme.id) \(role) \(ctx.appearance) \(ctx.colorDepth)")
                }
            }
        }
    }

    @Test("with no theme in the context, the resolver's own theme is used, as before")
    func nilFallsBack() {
        for theme in [Theme.swiss, .house, .platinum, .console] {
            let resolver = TerminalTokenResolver(theme: theme)
            for role in GUIColorRole.allCases {
                #expect(resolver.color(role, in: DesignContext.terminalTruecolor)
                        == resolver.color(role, in: DesignContext.terminalTruecolor.with(theme: theme)))
            }
        }
    }

    @Test("switching the theme in a context changes what the accent resolves to")
    func themesDiffer() {
        let resolver = TerminalTokenResolver()
        let accents = Set(Theme.all.map { resolver.color(.accent, in: DesignContext.terminalTruecolor.with(theme: $0)).color })
        #expect(accents.count > 1)
    }

    @Test("the accent is the theme's own accent value, read from the theme, in dark and in light")
    func accentComesFromTheTheme() {
        let resolver = TerminalTokenResolver()
        for theme in Theme.all {
            for (appearance, mode) in [(DesignContext.Appearance.dark, Appearance.dark), (.light, .light)] {
                let rgb = theme.palette.accent.value(in: mode, increasedContrast: false).rgb
                let expected = Color.truecolor(r: rgb.red, g: rgb.green, b: rgb.blue)
                let ctx = DesignContext(appearance: appearance, colorDepth: .truecolor).with(theme: theme)
                #expect(resolver.color(.accent, in: ctx).color == expected, "\(theme.id) \(appearance)")
            }
        }
    }

    @Test("a light-only theme in a dark context resolves to its own values and does not trap")
    func lightOnlyInDark() {
        let resolver = TerminalTokenResolver()
        let platinum = Theme.platinum
        #expect(platinum.appearances == .lightOnly)
        let dark = DesignContext(appearance: .dark, colorDepth: .truecolor).with(theme: platinum)
        for role in GUIColorRole.allCases { _ = resolver.color(role, in: dark) }
        #expect(resolver.color(.accent, in: dark) == TerminalTokenResolver(theme: platinum).color(.accent, in: DesignContext(appearance: .dark, colorDepth: .truecolor)))
    }

    @Test("rules, the title rule and type follow the context's theme too, not only colours")
    func structureFollowsTheTheme() {
        let resolver = TerminalTokenResolver()
        let ctx = DesignContext.terminalTruecolor
        for theme in Theme.all {
            let built = TerminalTokenResolver(theme: theme)
            let themed = ctx.with(theme: theme)
            for weight in [RuleWeight.hairline, .section, .page] {
                #expect(resolver.rule(weight, in: themed) == built.rule(weight, in: ctx), "\(theme.id) \(weight)")
            }
            #expect(resolver.titleRule(in: themed) == built.titleRule(in: ctx), "\(theme.id) title rule")
            for role in GUITypeRole.allCases {
                #expect(resolver.font(role, in: themed) == built.font(role, in: ctx), "\(theme.id) \(role)")
            }
        }
    }
}
