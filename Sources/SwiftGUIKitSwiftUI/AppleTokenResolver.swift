// AppleTokenResolver.swift
// SwiftGUIKitSwiftUI
//
// The Apple-side token resolver. It resolves the shared SwiftGUIKit token
// vocabulary (GUIColorRole / GUITypeRole / Symbol / SpaceToken) to native SwiftUI
// values by DEFERRING TO THE SYSTEM — which is what makes HIG the baseline by
// construction. It is a parallel resolver over the same vocabulary, not a
// conformance to the terminal-shaped TokenResolver (whose Resolved* types are
// cell-based).

#if canImport(SwiftUI)
import SwiftUI
import SwiftGUIKit
import DesignTokens

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Resolves SwiftGUIKit design tokens to native SwiftUI values.
///
/// A `Theme` (Swiss by default) supplies what the system cannot: the roles whose palette slot names no system
/// colour (Swiss's text-safe gain and loss, warning, the neutral mark grey, link, onAccent) resolve to the theme's
/// own values as dynamic colours that follow light, dark and Increase Contrast. Roles the system provides
/// (label, backgrounds, separator) and slots that name a system colour (Swiss accent: orange) defer to it.
public struct AppleTokenResolver: Sendable {

    /// The theme the resolver reads; Swiss unless supplied.
    public let theme: Theme

    /// The active symbol set (pluggable; `DefaultSymbolSet` unless overridden).
    public let symbols: any SymbolSet
    /// The capability/appearance context. Color and type still defer to the system
    /// (so appearance and Dynamic Type are the OS's job — the HIG baseline), but
    /// `density` and `pointer` are honored here for spacing and hit targets.
    public let context: DesignContext

    /// Creates an Apple token resolver.
    /// - Parameters:
    ///   - theme: The theme (default: Swiss).
    ///   - symbols: The symbol set (default: `DefaultSymbolSet()`).
    ///   - context: The design context (default: a desktop SwiftUI context —
    ///     `regular` density, `mouse` pointer).
    public init(theme: Theme = .swiss,
                symbols: any SymbolSet = DefaultSymbolSet(),
                context: DesignContext = DesignContext(density: .regular, pointer: .mouse, surface: .swiftUI)) {
        self.theme = theme
        self.symbols = symbols
        self.context = context
    }

    // MARK: Color — defers to system semantic colors

    /// Resolves a color role to a system semantic `Color`.
    ///
    /// `.accent` is system orange (`Color.orange`), the design system's accent, by default. It is
    /// deliberately not `Color.accentColor`, which is the person's own system accent and is usually
    /// blue. This resolver does not try to detect a custom system accent and honour it: telling
    /// macOS's "multicolor" setting from an explicitly chosen blue is unverified, so no such
    /// detection is attempted. Orange is for rules, large type and labelled marks, not small text.
    public func color(_ role: GUIColorRole) -> Color {
        let palette = theme.palette
        switch role {
        case .label: return .primary
        case .secondaryLabel: return .secondary
        case .background: return Self.systemBackground
        case .secondaryBackground: return Self.secondarySystemBackground
        case .separator: return Self.systemSeparator
        case .accent: return themed(palette.accent)
        case .destructive: return themed(palette.negative)
        case .success: return themed(palette.positive)
        case .warning: return themed(palette.warning)
        case .onAccent: return themed(palette.onAccent)
        case .link: return themed(palette.link)
        case .mark: return themed(palette.muted)
        }
    }

    /// A slot that names a system colour defers to it; one that does not takes the theme's own value.
    private func themed(_ slot: Adaptive) -> Color {
        if let name = slot.system { return Self.systemColor(name) }
        #if os(macOS)
        return Color(nsColor: Self.platformColor(slot))
        #elseif canImport(UIKit) && !os(watchOS) && !os(tvOS)
        return Color(uiColor: Self.platformColor(slot))
        #else
        // No dynamic provider on watchOS or tvOS: the context chooses the value.
        let value = slot.value(in: context.usesLightValues ? .light : .dark,
                               increasedContrast: context.wantsIncreasedContrast)
        return Color(.sRGB, red: Double(value.rgb.red) / 255, green: Double(value.rgb.green) / 255,
                     blue: Double(value.rgb.blue) / 255, opacity: value.alpha)
        #endif
    }

    private static func systemColor(_ name: SystemColorName) -> Color {
        switch name {
        case .orange: .orange
        case .indigo: .indigo
        case .green: .green
        case .purple: .purple
        case .yellow: .yellow
        case .blue: .blue
        case .red: .red
        case .cyan: .cyan
        case .pink: .pink
        case .mint: .mint
        case .gray: .gray
        }
    }

    #if os(macOS)
    /// A slot as a dynamic `NSColor` following light, dark and Increase Contrast.
    static func platformColor(_ slot: Adaptive) -> NSColor {
        NSColor(name: nil) { appearance in
            // `bestMatch` collapses the high-contrast names to the plain ones, so the name is read directly; the
            // workspace flag covers an effective appearance that stays `.aqua` with Increase Contrast on.
            let highContrastNames: [NSAppearance.Name] = [.accessibilityHighContrastAqua,
                                                          .accessibilityHighContrastDarkAqua]
            let dark = appearance.name == .darkAqua || appearance.name == .accessibilityHighContrastDarkAqua
                || appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let increased = highContrastNames.contains(appearance.name)
                || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let value = slot.value(in: dark ? .dark : .light, increasedContrast: increased)
            return NSColor(srgbRed: CGFloat(value.rgb.red) / 255, green: CGFloat(value.rgb.green) / 255,
                           blue: CGFloat(value.rgb.blue) / 255, alpha: CGFloat(value.alpha))
        }
    }
    #elseif canImport(UIKit) && !os(watchOS) && !os(tvOS)
    /// A slot as a dynamic `UIColor` following light, dark and Increase Contrast.
    static func platformColor(_ slot: Adaptive) -> UIColor {
        UIColor { traits in
            let value = slot.value(in: traits.userInterfaceStyle == .dark ? .dark : .light,
                                   increasedContrast: traits.accessibilityContrast == .high)
            return UIColor(red: CGFloat(value.rgb.red) / 255, green: CGFloat(value.rgb.green) / 255,
                           blue: CGFloat(value.rgb.blue) / 255, alpha: CGFloat(value.alpha))
        }
    }
    #endif

    // MARK: Rules, grid

    /// The Swiss tier of the theme: rule weights, the title rule and the grid.
    public var swiss: SwissTier { SwissTier(theme: theme) }

    /// The thickness of a rule weight in points, from the theme (Swiss 1, 3, 8).
    public func ruleWidth(_ weight: RuleWeight) -> CGFloat {
        CGFloat(swiss.points(of: weight))
    }

    // MARK: Type — defers to Dynamic Type text styles

    /// Resolves a type role to a Dynamic Type `Font`.
    public func font(_ role: GUITypeRole) -> Font {
        switch role {
        case .title: return .largeTitle
        case .heading: return .headline
        case .body: return .body
        case .caption: return .caption
        case .mono: return .body.monospaced()
        case .display: return .largeTitle.bold()
        }
    }

    // MARK: Symbols — the sf field becomes SF Symbols

    /// The SF Symbol name for a symbol, from the active ``SymbolSet``.
    public func symbolName(_ symbol: Symbol) -> String {
        symbols.mapping(for: symbol).sf
    }

    /// An SF Symbol `Image` for a symbol.
    public func image(_ symbol: Symbol) -> Image {
        Image(systemName: symbolName(symbol))
    }

    // MARK: Metrics

    /// The minimum interactive hit target, by pointer: 44 pt for touch (and the
    /// keyboard-safe default), 28 pt for a precise mouse pointer (HIG macOS).
    public var minHitTarget: CGFloat {
        switch context.pointer {
        case .touch, .none: return 44
        case .mouse: return 28
        }
    }

    /// Resolves a spacing token to points (8-pt rhythm), scaled by density:
    /// `compact` ×0.75, `regular` ×1, `spacious` ×1.5.
    public func spacing(_ token: SpaceToken) -> CGFloat {
        let base: CGFloat
        switch token {
        case .xs: base = 4
        case .s: base = 8
        case .m: base = 16
        case .l: base = 24
        case .xl: base = 40
        }
        return base * Self.densityScale(context.density)
    }

    /// The multiplier a density applies to the base 8-pt rhythm.
    private static func densityScale(_ density: DesignContext.Density) -> CGFloat {
        switch density {
        case .compact: return 0.75
        case .regular: return 1.0
        case .spacious: return 1.5
        }
    }

    // MARK: Platform-semantic surface colors

    // watchOS and tvOS have none of UIKit's background colours: the system draws the background there, so the
    // fallbacks below apply.
    private static var systemBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #elseif os(iOS) || os(visionOS)
        Color(uiColor: .systemBackground)
        #else
        Color.clear
        #endif
    }

    private static var secondarySystemBackground: Color {
        #if os(macOS)
        Color(nsColor: .underPageBackgroundColor)
        #elseif os(iOS) || os(visionOS)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color.gray.opacity(0.1)
        #endif
    }

    private static var systemSeparator: Color {
        #if os(macOS)
        Color(nsColor: .separatorColor)
        #elseif os(iOS) || os(visionOS) || os(tvOS)
        Color(uiColor: .separator)
        #else
        Color.gray.opacity(0.3)
        #endif
    }
}
#endif
