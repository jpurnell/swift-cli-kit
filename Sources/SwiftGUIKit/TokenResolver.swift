// TokenResolver.swift
// SwiftGUIKit
//
// The per-surface translation authority: turns a semantic token into concrete
// styling for a given `DesignContext`. On Apple platforms a resolver defers to
// the system (HIG baseline); on the terminal it synthesizes the nearest
// faithful equivalent.

import DesignTokens

/// Resolves semantic design tokens into concrete styling for one surface.
public protocol TokenResolver: Sendable {
    /// The active symbol set (pluggable; `DefaultSymbolSet` unless overridden).
    var symbols: any SymbolSet { get }

    /// Resolves a color role.
    func color(_ role: GUIColorRole, in ctx: DesignContext) -> ResolvedColor
    /// Resolves a type role.
    func font(_ role: GUITypeRole, in ctx: DesignContext) -> ResolvedFont
    /// Resolves a spacing token along an axis.
    func space(_ token: SpaceToken, axis: Axis, in ctx: DesignContext) -> Metric
    /// Resolves an elevation level.
    func elevation(_ level: Elevation, in ctx: DesignContext) -> ResolvedElevation
    /// Resolves a motion role (collapsed to zero when `reduceMotion` is set).
    func motion(_ role: MotionRole, in ctx: DesignContext) -> ResolvedMotion
    /// Resolves an interaction-state style.
    func style(for state: WidgetState, in ctx: DesignContext) -> ResolvedStateStyle
    /// Resolves a semantic symbol to a glyph, consulting `symbols`.
    func glyph(_ symbol: Symbol, in ctx: DesignContext) -> ResolvedGlyph
    /// The minimum interactive hit target for the surface.
    func minHitTarget(in ctx: DesignContext) -> Metric

    /// Resolves a theme's surface recipe for a role and state, as this surface can show it, or `nil` if it cannot or the theme has
    /// none. Defaulted: a resolver written before the surface layer answers `nil`.
    func surface(_ role: SurfaceRole, state: ComponentState, in ctx: DesignContext) -> ResolvedSurface?
    /// Resolves which window controls the theme draws, or `nil`. Defaulted likewise.
    func windowControls(in ctx: DesignContext) -> ResolvedWindowControls?
}

public extension TokenResolver {
    /// No surface layer: a resolver written before it has nothing to say about a recipe.
    func surface(_ role: SurfaceRole, state: ComponentState, in ctx: DesignContext) -> ResolvedSurface? { nil }
    /// No surface layer: nothing to say about window controls.
    func windowControls(in ctx: DesignContext) -> ResolvedWindowControls? { nil }
}
