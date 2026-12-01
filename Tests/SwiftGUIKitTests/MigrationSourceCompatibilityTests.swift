// MigrationSourceCompatibilityTests.swift
// SwiftGUIKit: the 2.x DesignContext call form, exactly as 2.x wrote it (Documentation/MigratingTo3Guide.md, section 5).

import Testing
import SwiftCLIKit
@testable import SwiftGUIKit

@Suite("DesignContext keeps its 2.x initialiser")
struct DesignContextMigrationTests {

    @Test("the eight-parameter 2.x call compiles, and the 3.0 fields take their defaults")
    func oldCall() {
        let context = DesignContext(
            appearance: .dark, density: .compact, colorDepth: .truecolor, glyphCapability: .unicode,
            pointer: .none, hasHover: false, reduceMotion: false, surface: .terminal)
        #expect(context.theme == nil)
        #expect(context.terminalColors == nil)
        #expect(!context.increasedContrast)
        #expect(context == DesignContext.terminalTruecolor)
    }
}
