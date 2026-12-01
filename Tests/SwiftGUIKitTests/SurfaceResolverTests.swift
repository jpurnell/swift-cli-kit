// SurfaceResolverTests.swift
// SwiftGUIKit: surface recipes and window controls on the terminal (RED first). Expected values are read from the themes' own
// recipes and palettes (DesignTokens), through a simple independent predicate, not from the resolver.
// Design: 2026-11-26_DesignTokensAdoption_LiveThemes.md, "Layer B"; ADR-003 (amended).

import Testing
import DesignTokens
import SwiftCLIKit
@testable import SwiftGUIKit

private let themed: [Theme] = Theme.all.filter { $0.surfaces != nil }
private let resolver = TerminalTokenResolver()

private func context(_ theme: Theme, depth: ColorCapability = .truecolor) -> DesignContext {
    DesignContext(colorDepth: depth, theme: theme)
}

/// A resolver that implements only what the protocol required before the surface layer, by forwarding.
private struct Bare: TokenResolver {
    let inner = TerminalTokenResolver()
    var symbols: any SymbolSet { inner.symbols }
    func color(_ role: GUIColorRole, in ctx: DesignContext) -> ResolvedColor { inner.color(role, in: ctx) }
    func font(_ role: GUITypeRole, in ctx: DesignContext) -> ResolvedFont { inner.font(role, in: ctx) }
    func space(_ token: SpaceToken, axis: Axis, in ctx: DesignContext) -> Metric { inner.space(token, axis: axis, in: ctx) }
    func elevation(_ level: Elevation, in ctx: DesignContext) -> ResolvedElevation { inner.elevation(level, in: ctx) }
    func motion(_ role: MotionRole, in ctx: DesignContext) -> ResolvedMotion { inner.motion(role, in: ctx) }
    func style(for state: WidgetState, in ctx: DesignContext) -> ResolvedStateStyle { inner.style(for: state, in: ctx) }
    func glyph(_ symbol: Symbol, in ctx: DesignContext) -> ResolvedGlyph { inner.glyph(symbol, in: ctx) }
    func minHitTarget(in ctx: DesignContext) -> Metric { inner.minHitTarget(in: ctx) }
}

@Suite("Surface recipes on the terminal")
struct SurfaceResolverTests {

    @Test("some shipped themes carry recipes (the tests below are not vacuous)")
    func themesExist() {
        #expect(themed.count >= 3)
    }

    @Test("a recipe resolves, and its corner is square exactly when the theme's radius is a uniform zero")
    func corners() throws {
        for theme in themed {
            for (role, states) in theme.surfaces?.recipes ?? [:] {
                for (state, recipe) in states {
                    let surface = try #require(resolver.surface(role, state: state, in: context(theme)), "\(theme.id) \(role) \(state)")
                    let square: Bool
                    if case .uniform(let radius) = recipe.radius, radius <= 0 { square = true } else { square = false }
                    #expect(surface.corner == (square ? .square : .rounded), "\(theme.id) \(role) \(state)")
                }
            }
        }
    }

    @Test("a state with no recipe of its own takes the role's rest recipe")
    func restFallback() throws {
        var checked = 0
        for theme in themed {
            for (role, states) in theme.surfaces?.recipes ?? [:] where states[.rest] != nil {
                for state in ComponentState.allCases where states[state] == nil {
                    #expect(resolver.surface(role, state: state, in: context(theme)) == resolver.surface(role, state: .rest, in: context(theme)))
                    checked += 1
                }
            }
        }
        #expect(checked > 0)
    }

    @Test("a role the theme has no recipe for, and a theme with no recipes at all, resolve to nothing")
    func absent() throws {
        let bare = try #require(Theme.all.first { $0.surfaces == nil })
        for role in SurfaceRole.allCases {
            #expect(resolver.surface(role, state: .rest, in: context(bare)) == nil)
        }
        let theme = try #require(themed.first)
        let missing = SurfaceRole.allCases.first { theme.surfaces?.recipes[$0] == nil }
        if let missing { #expect(resolver.surface(missing, state: .rest, in: context(theme)) == nil) }
    }

    @Test("the ink is the recipe's ink colour from the theme's palette, in the context's appearance")
    func ink() throws {
        let theme = try #require(themed.first)
        let (role, state, recipe) = try #require(firstRecipe(of: theme) { ColorRole(rawValue: $0.ink.source) != nil })
        let paletteRole = try #require(ColorRole(rawValue: recipe.ink.source))
        let rgb = theme.palette[paletteRole].value(in: .dark, increasedContrast: false).rgb
        let surface = try #require(resolver.surface(role, state: state, in: context(theme)))
        #expect(surface.ink == Color.truecolor(r: rgb.red, g: rgb.green, b: rgb.blue))
    }

    @Test("on the mono floor there is no fill and every colour is the terminal's own")
    func mono() throws {
        for theme in themed {
            for (role, states) in theme.surfaces?.recipes ?? [:] {
                for state in states.keys {
                    let surface = try #require(resolver.surface(role, state: state, in: context(theme, depth: .none)))
                    #expect(surface.fill == nil)
                    #expect(surface.ink == .default)
                    if let edge = surface.edge { #expect(edge.color == .default) }
                }
            }
        }
    }

    @Test("edges: a recipe with stripes has an edge, heavy when a stripe is two or more wide; one without has none")
    func edges() {
        var withEdge = 0
        var without = 0
        for theme in themed {
            for (role, states) in theme.surfaces?.recipes ?? [:] {
                for (state, recipe) in states {
                    let sides = recipe.edges.map { [$0.top, $0.leading, $0.bottom, $0.trailing] } ?? []
                    let steps = sides.first { !$0.isEmpty } ?? []
                    let surface = resolver.surface(role, state: state, in: context(theme))
                    if steps.isEmpty {
                        #expect(surface?.edge == nil, "\(theme.id) \(role) \(state)")
                        without += 1
                    } else {
                        let heavy = steps.contains { $0.width >= 2 }
                        #expect(surface?.edge?.weight == (heavy ? .heavy : .single), "\(theme.id) \(role) \(state)")
                        withEdge += 1
                    }
                }
            }
        }
        #expect(withEdge > 0)
        #expect(without > 0)
    }

    @Test("a conformer written before the surface layer still compiles, and answers nothing for it")
    func defaults() {
        let old = Bare()
        #expect(old.surface(.panel, state: .rest, in: .terminalTruecolor) == nil)
        #expect(old.windowControls(in: .terminalTruecolor) == nil)
    }
}

@Suite("Window controls on the terminal")
struct WindowControlsResolverTests {

    @Test("a theme with window controls reports them, leading and trailing as the theme says")
    func system7() throws {
        let theme = try #require(Theme.all.first { $0.id == "system7" })
        let controls = try #require(resolver.windowControls(in: context(theme)))
        #expect(controls.leading == [.close])
        #expect(controls.trailing == [.zoom])
    }

    @Test("a theme without them reports none")
    func none() throws {
        let theme = try #require(Theme.all.first { $0.windowControls == nil })
        #expect(resolver.windowControls(in: context(theme)) == nil)
    }
}

private func firstRecipe(of theme: Theme, where matches: (SurfaceRecipe) -> Bool) -> (SurfaceRole, ComponentState, SurfaceRecipe)? {
    for role in SurfaceRole.allCases {
        for state in ComponentState.allCases {
            if let recipe = theme.surfaces?.recipes[role]?[state], matches(recipe) { return (role, state, recipe) }
        }
    }
    return nil
}
