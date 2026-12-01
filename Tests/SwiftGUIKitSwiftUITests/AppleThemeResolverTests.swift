// AppleThemeResolverTests.swift
// SwiftGUIKitSwiftUI
//
// The Apple resolver takes a Theme. System-named slots defer to the system; the rest use the theme's own
// values as dynamic colours that follow light, dark and Increase Contrast.

#if canImport(SwiftUI)
import Testing
import SwiftUI
import SwiftGUIKit
import DesignTokens
@testable import SwiftGUIKitSwiftUI

#if os(macOS)
import AppKit
#endif

@Suite("AppleTokenResolver reads the Swiss Theme")
struct AppleThemeResolverTests {

    let resolver = AppleTokenResolver()

    @Test("the default theme is Swiss")
    func defaultSwiss() {
        #expect(resolver.theme.id == "swiss")
    }

    @Test("accent still defers to system orange")
    func accent() {
        #expect(resolver.color(.accent) == .orange)
    }

    @Test("structural roles still defer to the system")
    func structural() {
        #expect(resolver.color(.label) == .primary)
        #expect(resolver.color(.secondaryLabel) == .secondary)
    }

    @Test("gain and loss are the theme's text-safe values, not system green and red")
    func gainLossNotSystem() {
        #expect(resolver.color(.success) != .green)
        #expect(resolver.color(.destructive) != .red)
    }

    @Test("rule widths and title rule come from the theme")
    func rules() {
        #expect(resolver.ruleWidth(.hairline) == 1)
        #expect(resolver.ruleWidth(.section) == 3)
        #expect(resolver.ruleWidth(.page) == 8)
        #expect(resolver.swiss.titleRule?.placement == .aboveTitle)
        #expect(resolver.swiss.grid.columns == 12)
    }

    @Test("display defers to Dynamic Type, bold")
    func display() {
        #expect(resolver.font(.display) == .largeTitle.bold())
    }

    // The Increase Contrast slots are not exercised here: with the system setting off, macOS reports
    // `NSAppearance(named: .accessibilityHighContrastAqua).name` as plain Aqua, so the provider cannot see them.
    // The slot selection itself is the package's `Adaptive.value(in:increasedContrast:)`, tested there.
    #if os(macOS)
    private func srgb(_ color: NSColor, _ name: NSAppearance.Name) -> UInt32? {
        guard let appearance = NSAppearance(named: name) else { return nil }
        var result: UInt32?
        appearance.performAsCurrentDrawingAppearance {
            guard let c = color.usingColorSpace(.sRGB) else { return }
            let r = UInt32((c.redComponent * 255).rounded())
            let g = UInt32((c.greenComponent * 255).rounded())
            let b = UInt32((c.blueComponent * 255).rounded())
            result = (r << 16) | (g << 8) | b
        }
        return result
    }

    @Test("text-safe positive follows light and dark on macOS")
    func dynamicPositive() {
        let color = AppleTokenResolver.platformColor(Theme.textSafePositive)
        #expect(srgb(color, .aqua) == 0x268053)
        #expect(srgb(color, .darkAqua) == 0x30D158)
    }

    @Test("text-safe negative follows light and dark on macOS")
    func dynamicNegative() {
        let color = AppleTokenResolver.platformColor(Theme.textSafeNegative)
        #expect(srgb(color, .aqua) == 0xDB2C2C)
        #expect(srgb(color, .darkAqua) == 0xFF4245)
    }
    #endif
}
#endif
