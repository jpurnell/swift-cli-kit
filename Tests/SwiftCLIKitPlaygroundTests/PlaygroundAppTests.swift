// PlaygroundAppTests.swift
// SwiftCLIKitPlayground: the playground on App.run, driven by keys on a TestBackend.

import Testing
import SwiftCLIKit
import SwiftGUIKit
@testable import SwiftCLIKitPlayground

private func rowsOf(_ buffer: CellBuffer, width: Int, height: Int) -> [String] {
    (0..<height).map { y in
        var line = String((0..<width).map { buffer[$0, y].character })
        while line.hasSuffix(" ") { line.removeLast() }
        return line
    }
}

private func waitUntil(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<2_000_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

@Suite("The playground on App.run")
struct PlaygroundAppTests {

    @Test("it draws the title, the list and the first demo, then follows the keys, and q ends it")
    func drives() async throws {
        let backend = TestBackend(width: 100, height: 30)
        let run = Task { try await Playground.app().run(on: backend, clock: ManualClock()) }
        func screen() -> [String] { rowsOf(backend.currentBuffer, width: 100, height: 30) }

        #expect(await waitUntil { screen().first?.hasPrefix("SwiftCLIKit playground") == true })
        #expect(screen().contains { $0.contains("feedback: Gauge") })
        #expect(screen().contains { $0.contains("• value: 0.6") })

        await backend.inject(.key(.enter))
        await backend.inject(.key(.character("+")))
        #expect(await waitUntil { screen().contains { $0.contains("▸ value: 0.7") } })

        await backend.inject(.key(.character("t")))
        #expect(await waitUntil { screen().contains { !$0.contains("theme swiss") && $0.contains("theme ") } })

        await backend.inject(.key(.character("q")))
        try await run.value
    }
}
