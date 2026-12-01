// ThemeTests.swift
// SwiftCLIKit
// Created by Justin Purnell on 2026-04-10.

import Testing
import Foundation
@testable import SwiftCLIKit

@Suite("TerminalTheme")
struct ThemeTests {

    @Test("dark theme has correct name and non-default colors")
    func darkThemeExists() {
        let theme = TerminalTheme.dark
        #expect(theme.name == "dark")
        // All semantic colors should be non-default (not all .ansi8(.white))
        #expect(theme.primary != .default || theme.error != .default || theme.success != .default)
    }

    @Test("light theme has correct name")
    func lightThemeExists() {
        let theme = TerminalTheme.light
        #expect(theme.name == "light")
    }

    @Test("style generation uses correct theme roles")
    func styleGeneration() {
        let theme = TerminalTheme.dark
        let style = theme.style(fg: \.error, bg: \.surface, attributes: .bold)
        #expect(style.fg == theme.error)
        #expect(style.bg == theme.surface)
        #expect(style.attributes == .bold)
    }

    @Test("Codable round-trip preserves theme")
    func codableRoundTrip() throws {
        let original = TerminalTheme.dark
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TerminalTheme.self, from: data)
        #expect(decoded == original)
    }

    @Test("equality: same themes equal, different themes not equal")
    func equalityCheck() {
        #expect(TerminalTheme.dark == TerminalTheme.dark)
        #expect(TerminalTheme.dark != TerminalTheme.light)
    }
}
