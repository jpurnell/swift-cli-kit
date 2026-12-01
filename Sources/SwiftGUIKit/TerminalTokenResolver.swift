// TerminalTokenResolver.swift
// SwiftGUIKit
//
// The terminal `TokenResolver` — the `Theme` evolution. It synthesizes the HIG
// semantics of each token onto a terminal cell grid, honoring three floor rules:
//   1. mono-floor  — status is never color-only; it carries a symbol prefix.
//   2. vertical halving — spacing is halved on the vertical axis (2:1 cell aspect).
//   3. glyph-by-capability — unicode vs ASCII chosen from `DesignContext`.

import SwiftCLIKit
import DesignTokens

/// A `TokenResolver` that renders tokens to a terminal, driven by a `DesignTokens.Theme` and
/// a pluggable `SymbolSet`.
///
/// Colour roles resolve from the theme's palette per appearance and contrast level (see ``DesignContext``);
/// the one exception is `label`, which stays the terminal's own foreground so a green-on-black terminal
/// stays green on black.
public struct TerminalTokenResolver: TokenResolver {

    /// The theme this resolver draws colours and rules from.
    public let theme: Theme
    /// The active symbol set.
    public let symbols: any SymbolSet

    /// Creates a terminal resolver.
    /// - Parameters:
    ///   - theme: The theme (default: Swiss).
    ///   - symbols: The symbol set (default: `DefaultSymbolSet()`).
    public init(theme: Theme = .swiss, symbols: any SymbolSet = DefaultSymbolSet()) {
        self.theme = theme
        self.symbols = symbols
    }

    /// The Swiss tier of the theme: rule weights, the title rule and the grid.
    public var swiss: SwissTier { SwissTier(theme: theme) }

    /// The Swiss tier of the theme in force for `ctx`: the context's theme if it has one, else this resolver's.
    public func swiss(in ctx: DesignContext) -> SwissTier { SwissTier(theme: activeTheme(ctx)) }

    /// The context's theme if it has one, else this resolver's own.
    private func activeTheme(_ ctx: DesignContext) -> Theme { ctx.theme ?? theme }

    // MARK: Surfaces

    /// The recipe's colour as a terminal colour (its light or dark value, as truecolor, degraded to the context's depth), or `nil`
    /// if the theme has no colour of that name. A reference is a colour role's raw value or one of the theme's own extras.
    private func recipeColor(_ reference: ColourReference, in theme: Theme, _ ctx: DesignContext) -> Color? {
        let slot = ColorRole(rawValue: reference.source).map { theme.palette[$0] } ?? theme.palette.extras[reference.source]
        return slot.map { paletteColor($0, ctx) }
    }

    /// A theme's surface recipe for a role as the terminal can show it: a cell-level approximation, since a recipe is made of
    /// pixels. The corner is square or rounded; the edge is the first side that has stripes, heavy if a stripe is two or more wide;
    /// the fill is the first solid layer; the ink is the recipe's. Gradients, patterns, shadows and blur are dropped. A state with
    /// no recipe of its own takes the role's rest recipe; a role the theme has no recipe for, or a theme with no recipes, gives `nil`.
    /// On the mono floor there is no fill and every colour is the terminal's own.
    public func surface(_ role: SurfaceRole, state: ComponentState, in ctx: DesignContext) -> ResolvedSurface? {
        let theme = activeTheme(ctx)
        guard let states = theme.surfaces?.recipes[role], let recipe = states[state] ?? states[.rest] else { return nil }
        let mono = ctx.isMonoFloor

        let corner: ResolvedSurface.Corner
        if case .uniform(let radius) = recipe.radius, radius <= 0 { corner = .square } else { corner = .rounded }

        var edge: ResolvedSurface.Edge?
        if let edges = recipe.edges, let steps = [edges.top, edges.leading, edges.bottom, edges.trailing].first(where: { !$0.isEmpty }),
           let first = steps.first {
            let color = mono ? Color.default : (recipeColor(first.colour, in: theme, ctx) ?? .default)
            edge = ResolvedSurface.Edge(color: color, weight: steps.contains { $0.width >= 2 } ? .heavy : .single)
        }

        var fill: Color?
        if !mono {
            for layer in recipe.layers {
                if case .fill(let reference) = layer {
                    fill = recipeColor(reference, in: theme, ctx)
                    break
                }
            }
        }

        let ink = mono ? Color.default : (recipeColor(recipe.ink, in: theme, ctx) ?? .default)
        return ResolvedSurface(corner: corner, edge: edge, fill: fill, ink: ink)
    }

    /// Which window controls the theme draws, and on which side; `nil` for a theme that has none.
    public func windowControls(in ctx: DesignContext) -> ResolvedWindowControls? {
        guard let controls = activeTheme(ctx).windowControls else { return nil }
        return ResolvedWindowControls(leading: controls.leading, trailing: controls.trailing)
    }

    // MARK: Color

    /// Resolves a color role to a terminal color, dimming/bolding and adding a
    /// mono-floor prefix as the context requires.
    public func color(_ role: GUIColorRole, in ctx: DesignContext) -> ResolvedColor {
        let mono = ctx.isMonoFloor
        // High contrast: `.dim` lowers contrast, so drop it, so de-emphasis then
        // reads through hue alone, keeping every glyph at full strength.
        let deemphasis: CellAttributes = ctx.wantsIncreasedContrast ? [] : .dim
        let palette = activeTheme(ctx).palette
        switch role {
        case .label:
            return ResolvedColor(color: .default)
        case .secondaryLabel:
            // De-emphasis reads on every surface via dim; color adds nuance.
            return ResolvedColor(color: mono ? .default : paletteColor(palette.secondaryInk, ctx), attributes: deemphasis)
        case .background:
            return ResolvedColor(color: mono ? .default : paletteColor(palette.background, ctx))
        case .secondaryBackground:
            return ResolvedColor(color: mono ? .default : paletteColor(palette.surface, ctx))
        case .separator:
            return ResolvedColor(color: mono ? .default : paletteColor(palette.rule, ctx), attributes: deemphasis)
        case .accent:
            return mono
                ? ResolvedColor(color: .default, attributes: .bold)
                : fittedAccent(palette.accent, ctx)
        case .onAccent:
            return ResolvedColor(color: mono ? .default : paletteColor(palette.onAccent, ctx))
        case .link:
            return mono
                ? ResolvedColor(color: .default, attributes: .underline)
                : ResolvedColor(color: paletteColor(palette.link, ctx), attributes: .underline)
        case .mark:
            // The neutral mark grey. On the mono floor it is the dim default so it still reads as quieter.
            return mono
                ? ResolvedColor(color: .default, attributes: .dim)
                : ResolvedColor(color: paletteColor(palette.muted, ctx))
        case .destructive:
            return statusColor(palette.negative, prefix: "!", mono: mono, ctx: ctx)
        case .success:
            return statusColor(palette.positive, prefix: successPrefix(ctx), mono: mono, ctx: ctx)
        case .warning:
            return statusColor(palette.warning, prefix: warningPrefix(ctx), mono: mono, ctx: ctx)
        }
    }

    /// The contrast the accent is held to against the terminal's background: the standard for a mark or control that is not text.
    static let accentContrastTarget = 3.0

    /// The accent. When the terminal's real background is known it is moved, in lightness and keeping its hue, to the nearest colour
    /// that reads on it; when no colour of that hue can, it is the terminal's own foreground in bold, as the mono floor does.
    private func fittedAccent(_ slot: Adaptive, _ ctx: DesignContext) -> ResolvedColor {
        guard let background = ctx.terminalColors?.background else {
            return ResolvedColor(color: paletteColor(slot, ctx))
        }
        let value = slot.value(in: ctx.usesLightValues ? .light : .dark, increasedContrast: ctx.wantsIncreasedContrast).rgb
        let accent = TerminalRGB(r: value.red, g: value.green, b: value.blue)
        guard let fitted = ContrastFit.fit(accent, against: background, target: Self.accentContrastTarget) else {
            return ResolvedColor(color: .default, attributes: .bold)
        }
        return ResolvedColor(color: Color.truecolor(r: fitted.r, g: fitted.g, b: fitted.b).downsampled(to: ctx.colorDepth))
    }

    /// A palette slot as a terminal colour for the context: its light or dark value at the standard or increased
    /// contrast level, as truecolor, then degraded to the context's depth by the negotiation every colour uses.
    /// Alpha is ignored: a terminal cell has none.
    private func paletteColor(_ slot: Adaptive, _ ctx: DesignContext) -> Color {
        let value = slot.value(in: ctx.usesLightValues ? .light : .dark, increasedContrast: ctx.wantsIncreasedContrast)
        let rgb = value.rgb
        return Color.truecolor(r: rgb.red, g: rgb.green, b: rgb.blue).downsampled(to: ctx.colorDepth)
    }

    /// Status colors keep their hue when color is available; on the mono floor
    /// they drop to bold + a symbol prefix so meaning survives.
    private func statusColor(_ slot: Adaptive, prefix: String, mono: Bool, ctx: DesignContext) -> ResolvedColor {
        mono
            ? ResolvedColor(color: .default, attributes: .bold, monoPrefix: prefix)
            : ResolvedColor(color: paletteColor(slot, ctx))
    }

    /// The glyph that carries a status role's meaning, at every colour depth.
    ///
    /// Colour alone is not enough on a terminal: green status on a green-on-black terminal is invisible as
    /// colour. A renderer prints this glyph beside the status text whether or not colour is available;
    /// ``ResolvedColor/monoPrefix`` is the same glyph, set only on the mono floor.
    ///
    /// - Returns: The glyph for `success`, `warning` and `destructive`; `nil` for every other role.
    public func statusGlyph(_ role: GUIColorRole, in ctx: DesignContext) -> String? {
        switch role {
        case .success: successPrefix(ctx)
        case .warning: warningPrefix(ctx)
        case .destructive: "!"
        default: nil
        }
    }

    private func successPrefix(_ ctx: DesignContext) -> String {
        ctx.glyphCapability >= .unicode ? "✓" : "+"
    }

    private func warningPrefix(_ ctx: DesignContext) -> String {
        ctx.glyphCapability >= .unicode ? "⚠" : "*"
    }

    // MARK: Rules

    /// Resolves a rule weight to the glyph that draws it: light, heavy and double box-drawing lines
    /// (`-`, `=`, `#` on an ASCII terminal), with the theme's thickness in points.
    public func rule(_ weight: RuleWeight, in ctx: DesignContext) -> ResolvedRule {
        let unicode = ctx.glyphCapability >= .unicode
        let glyph: String
        switch weight {
        case .hairline: glyph = unicode ? "─" : "-"
        case .section: glyph = unicode ? "━" : "="
        case .page: glyph = unicode ? "═" : "#"
        }
        return ResolvedRule(weight: weight, glyph: glyph, points: swiss(in: ctx).points(of: weight))
    }

    /// The theme's title rule as terminal cells, or `nil` when it has none. The gap is the theme's points over
    /// its base unit, halved on the vertical axis (cells are about twice as tall as wide) and rounded up.
    public func titleRule(in ctx: DesignContext) -> ResolvedTitleRule? {
        let tier = swiss(in: ctx)
        guard let spec = tier.titleRule else { return nil }
        let base = tier.grid.baseUnit
        let units = base > 0 ? spec.gapPoints / base : 0
        let gapCells = Int((units / 2).rounded(.up))
        return ResolvedTitleRule(placement: spec.placement, glyph: rule(spec.weight, in: ctx).glyph,
                                 color: spec.colour, gapCells: gapCells)
    }

    // MARK: Type

    /// Resolves a type role to terminal weight/dim (the terminal has one size).
    public func font(_ role: GUITypeRole, in ctx: DesignContext) -> ResolvedFont {
        switch role {
        case .title:   return ResolvedFont(attributes: .bold)
        case .heading: return ResolvedFont(attributes: .bold)
        case .body:    return ResolvedFont()
        case .caption: return ResolvedFont(attributes: .dim)
        case .mono:    return ResolvedFont() // the terminal is already monospaced
        case .display:
            // One cell size: the display register is bold (when the theme's is) and its case.
            let spec = activeTheme(ctx).structure.type.display
            return ResolvedFont(attributes: spec.weight >= 600 ? .bold : [],
                                caseTransform: spec.uppercase ? .upper : .none)
        }
    }

    // MARK: Spacing

    /// Resolves a spacing token to terminal cells, halving the vertical axis.
    /// Density adds breathing room above the inherently compact terminal floor:
    /// `regular` adds one cell, `spacious` two (to non-zero spacing only).
    public func space(_ token: SpaceToken, axis: Axis, in ctx: DesignContext) -> Metric {
        var base: Int
        switch token {
        case .xs: base = 0
        case .s:  base = 1
        case .m:  base = 2
        case .l:  base = 3
        case .xl: base = 4
        }
        switch ctx.density {
        case .compact:  break
        case .regular:  if base > 0 { base += 1 }
        case .spacious: if base > 0 { base += 2 }
        }
        // Terminal cells are ~2:1 (tall), so halve vertical spacing, rounding up.
        let cells = axis == .vertical ? (base + 1) / 2 : base
        return .cells(cells)
    }

    // MARK: Elevation

    /// Resolves an elevation level to terminal border/shadow presence.
    public func elevation(_ level: Elevation, in ctx: DesignContext) -> ResolvedElevation {
        switch level {
        case .flat:    return ResolvedElevation(bordered: false, shadow: false)
        case .raised:  return ResolvedElevation(bordered: true, shadow: false)
        case .overlay: return ResolvedElevation(bordered: true, shadow: true)
        }
    }

    // MARK: Motion

    /// Resolves a motion role to a duration in milliseconds (0 under reduce-motion).
    public func motion(_ role: MotionRole, in ctx: DesignContext) -> ResolvedMotion {
        if ctx.reduceMotion { return ResolvedMotion(durationMilliseconds: 0) }
        switch role {
        case .none:       return ResolvedMotion(durationMilliseconds: 0)
        case .standard:   return ResolvedMotion(durationMilliseconds: 120)
        case .emphasized: return ResolvedMotion(durationMilliseconds: 250)
        }
    }

    // MARK: State

    /// Resolves an interaction state to terminal attributes and an optional marker.
    public func style(for state: WidgetState, in ctx: DesignContext) -> ResolvedStateStyle {
        switch state {
        case .normal:   return ResolvedStateStyle()
        case .focused:  return ResolvedStateStyle(attributes: .reverse)
        case .selected: return ResolvedStateStyle(marker: ctx.glyphCapability >= .unicode ? "›" : ">")
        case .disabled: return ResolvedStateStyle(attributes: .dim)
        }
    }

    // MARK: Symbol

    /// Resolves a symbol to a glyph, choosing unicode or ASCII by capability.
    public func glyph(_ symbol: Symbol, in ctx: DesignContext) -> ResolvedGlyph {
        let mapping = symbols.mapping(for: symbol)
        let text = ctx.glyphCapability >= .unicode ? mapping.unicode : mapping.ascii
        return ResolvedGlyph(text)
    }

    // MARK: Hit target

    /// The minimum interactive hit target on a terminal — one cell for a keyboard
    /// or mouse, two cells under touch (fingers are coarser than a cursor).
    public func minHitTarget(in ctx: DesignContext) -> Metric {
        switch ctx.pointer {
        case .none, .mouse: return .cells(1)
        case .touch:        return .cells(2)
        }
    }
}
