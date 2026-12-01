// DesignContext.swift
// SwiftGUIKit
//
// The adaptivity axis — one cross-surface generalization of SwiftUI's
// Environment / trait collection. Resolvers read it; components mostly don't.

import SwiftCLIKit
import DesignTokens

/// The capability and appearance context a `TokenResolver` resolves against.
public struct DesignContext: Sendable, Equatable {

    /// The active appearance mode.
    public enum Appearance: Sendable, Hashable {
        case light
        case dark
        case highContrast
        case system
    }

    /// Layout density; the terminal is inherently ultra-compact.
    public enum Density: Sendable, Hashable { case compact, regular, spacious }

    /// The pointing capability. `none` means keyboard-first (terminal), which
    /// forces focus to be *visible* rather than relying on hover.
    public enum Pointer: Sendable, Hashable { case none, mouse, touch }

    /// The glyph fidelity available for symbols.
    public enum GlyphCapability: Int, Sendable, Hashable, Comparable {
        /// ASCII only (limited fonts).
        case ascii
        /// Unicode / nerd-font glyphs.
        case unicode
        /// Native symbol rendering (e.g. SF Symbols).
        case native

        /// Orders capabilities from least (`ascii`) to most (`native`) capable.
        public static func < (lhs: GlyphCapability, rhs: GlyphCapability) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// The rendering surface a resolver is targeting.
    public enum SurfaceKind: Sendable, Hashable {
        case terminal
        case ssh
        case swiftUI
        case appKit
        case dom
    }

    /// The active appearance mode.
    public var appearance: Appearance
    /// The layout density.
    public var density: Density
    /// The color fidelity of the surface (reuses SwiftCLIKit's negotiation type).
    public var colorDepth: ColorCapability
    /// The glyph fidelity of the surface.
    public var glyphCapability: GlyphCapability
    /// The pointing capability.
    public var pointer: Pointer
    /// Whether hover is available (false on terminal and touch).
    public var hasHover: Bool
    /// Whether the user prefers reduced motion.
    public var reduceMotion: Bool
    /// The rendering surface.
    public var surface: SurfaceKind
    /// Whether the person asked for increased contrast. Independent of ``appearance``, so light and dark each
    /// have an increased-contrast form; ``Appearance/highContrast`` implies it.
    public var increasedContrast: Bool

    /// The terminal's real default colours, once known, or `nil`. With them the terminal resolver fits the accent to the background
    /// the person actually has; without them it behaves as before. An app fills this from ``SwiftCLIKit/Event/terminalColors(_:)``.
    public var terminalColors: TerminalColors?

    /// The theme to resolve against, or `nil` (the default) for the resolver's own.
    ///
    /// Switching themes is assigning this: the resolvers read it on every call, so nothing else changes and no object has to be
    /// told. The renderer repaints every cell when it differs from the previous frame's.
    public var theme: Theme? {
        get { themeBox?.theme }
        set { themeBox = newValue.map(ThemeBox.init) }
    }

    /// The theme, behind a reference. A `Theme` is about 3.5 KB inline, and a context is passed by value down the recursive
    /// renderers, so holding it inline made every frame of the recursion that much bigger and overflowed small thread stacks.
    private var themeBox: ThemeBox?

    /// Creates a design context.
    public init(
        appearance: Appearance = .dark,
        density: Density = .compact,
        colorDepth: ColorCapability = .truecolor,
        glyphCapability: GlyphCapability = .unicode,
        pointer: Pointer = .none,
        hasHover: Bool = false,
        reduceMotion: Bool = false,
        surface: SurfaceKind = .terminal,
        increasedContrast: Bool = false,
        theme: Theme? = nil,
        terminalColors: TerminalColors? = nil
    ) {
        self.appearance = appearance
        self.density = density
        self.colorDepth = colorDepth
        self.glyphCapability = glyphCapability
        self.pointer = pointer
        self.hasHover = hasHover
        self.reduceMotion = reduceMotion
        self.surface = surface
        self.increasedContrast = increasedContrast
        self.themeBox = theme.map(ThemeBox.init)
        self.terminalColors = terminalColors
    }

    /// A copy of this context with `theme` replaced; this context is unchanged.
    public func with(theme: Theme?) -> DesignContext {
        var copy = self
        copy.theme = theme
        return copy
    }

    /// Whether this context is a color-less "mono floor" — status must not be
    /// conveyed by color alone here.
    public var isMonoFloor: Bool { colorDepth == .none }

    /// Whether a theme's light values apply: only `.light` selects them. A terminal is dark by default and
    /// cannot ask the OS, so `.dark`, `.highContrast` and `.system` take the dark values.
    public var usesLightValues: Bool { appearance == .light }

    /// Whether increased-contrast values apply: the flag, or the `.highContrast` appearance.
    public var wantsIncreasedContrast: Bool { increasedContrast || appearance == .highContrast }

    // MARK: Terminal presets

    /// A truecolor terminal with unicode glyphs.
    public static let terminalTruecolor = DesignContext(
        colorDepth: .truecolor, glyphCapability: .unicode)

    /// A colorless, ASCII-only terminal — the poorest faithful floor.
    public static let terminalMono = DesignContext(
        colorDepth: .none, glyphCapability: .ascii)
}

/// An immutable, shareable holder for a `Theme`, so ``DesignContext`` stays a few words wide. Equal when the themes are equal.
private final class ThemeBox: Sendable, Equatable {
    let theme: Theme

    init(_ theme: Theme) {
        self.theme = theme
    }

    static func == (lhs: ThemeBox, rhs: ThemeBox) -> Bool {
        lhs === rhs || lhs.theme == rhs.theme
    }
}
