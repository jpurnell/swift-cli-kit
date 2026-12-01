// MigrationSourceCompatibilityTests.swift
// SwiftCLIKit: the 2.x call forms that Documentation/MigratingTo3Guide.md says still compile, written exactly as 2.x wrote them.
// If one stops compiling, the guide (and the 3.0.0 ledger) is wrong.

import Testing
@testable import SwiftCLIKit

@Suite("Source compatibility with 2.x call forms")
struct MigrationSourceCompatibilityTests {

    @Test("RealBackend() and KeyDecoder(maxPasteBytes:) are still callable as in 2.x")
    func oldInitialisers() throws {
        let backend = RealBackend()
        let stream = try #require(backend.resizes)
        #expect(type(of: stream) == AsyncStream<TerminalSize>.self)
        var decoder = KeyDecoder(maxPasteBytes: 64)
        #expect(decoder.takeColorReplies().isEmpty)
    }

    @Test("a 2.x App still compiles and runs through App.run() with no arguments' defaults")
    func appRunDefaults() async throws {
        let app = App<Int, Int>(initialModel: 0, update: { model, message in model += message; return [] }, view: { _ in { _ in } })
        // The call form is what is under test; a TestBackend that ends input at once stands in for the terminal.
        let backend = TestBackend(width: 10, height: 3)
        backend.endInput()
        try await app.run(on: backend, clock: ManualClock())
        // It set the terminal up, drew nothing it needed to, and restored the terminal on the way out.
        #expect(backend.callLog.first == "enableRawMode")
        #expect(backend.callLog.contains("disableRawMode"))
    }
}
