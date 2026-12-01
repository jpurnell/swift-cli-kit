// MigrationSourceCompatibilityTests.swift
// SwiftGUIKitSwiftUI: the 2.x AppleTokenResolver call form (Documentation/MigratingTo3Guide.md, section 5).

#if canImport(SwiftUI)
import Testing
import SwiftGUIKit
@testable import SwiftGUIKitSwiftUI

@Suite("AppleTokenResolver keeps its 2.x initialiser")
struct AppleTokenResolverMigrationTests {

    @Test("init(symbols:context:) compiles, and the theme defaults to Swiss")
    func oldCall() {
        let resolver = AppleTokenResolver(symbols: DefaultSymbolSet(), context: DesignContext(surface: .swiftUI))
        #expect(resolver.theme.id == "swiss")
    }
}
#endif
