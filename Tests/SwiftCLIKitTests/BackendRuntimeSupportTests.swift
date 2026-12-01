// BackendRuntimeSupportTests.swift
// SwiftCLIKit
// What the App runtime needs from a backend (RED first): optional resize notifications, a hook for each presented frame, and
// a call log on TestBackend. Design: project/plans/proposals/2026-11-26_AppRuntime.md §4.

import Testing
@testable import SwiftCLIKit

/// A backend written against only the requirements that existed before 3.0.0. If this stops compiling, the new requirements
/// are not defaulted and every existing conformer would break.
private final class MinimalBackend: TerminalBackend, Sendable {
    func enableRawMode() throws {}
    func disableRawMode() {}
    func readKey() -> Key? { nil }
    func terminalSize() -> TerminalSize { TerminalSize(columns: 10, rows: 2) }
    func write(_ string: String) {}
    func enterAlternateScreen() {}
    func leaveAlternateScreen() {}
    func enableMouse() {}
    func disableMouse() {}
    func hideCursor() {}
    func showCursor() {}
}

@Suite("TerminalBackend: what the runtime adds")
struct TerminalBackendRuntimeRequirementsTests {

    @Test("a conformer written before 3.0.0 still compiles, with no resize stream and a frame hook that does nothing")
    func oldConformerStillWorks() {
        let backend: any TerminalBackend = MinimalBackend()
        #expect(backend.resizes == nil)
        backend.present(CellBuffer(width: 2, height: 1))   // must not trap or require anything
    }

    @Test("a real terminal reports its resizes")
    func realBackendHasResizes() throws {
        let stream = try #require(RealBackend().resizes)
        #expect(type(of: stream) == AsyncStream<TerminalSize>.self)
    }

    @Test("a test backend has no resize stream of its own, so the runtime polls its size")
    func testBackendResizes() {
        #expect(TestBackend(width: 4, height: 2).resizes == nil)
    }

    @Test("presenting a frame on a test backend records it as the current screen and in the history")
    func testBackendRecordsFrames() {
        let backend = TestBackend(width: 3, height: 1)
        var buffer = CellBuffer(width: 3, height: 1)
        buffer[0, 0] = Cell(character: "x")
        let asBackend: any TerminalBackend = backend
        asBackend.present(buffer)
        #expect(backend.currentBuffer[0, 0].character == "x")
        #expect(backend.renderHistory.count == 1)
    }
}

@Suite("TestBackend: call log")
struct TestBackendCallLogTests {

    @Test("lifecycle calls are logged in the order they happen")
    func order() throws {
        let backend = TestBackend(width: 4, height: 2)
        try backend.enableRawMode()
        backend.enterAlternateScreen()
        backend.hideCursor()
        backend.enableMouse()
        backend.disableMouse()
        backend.showCursor()
        backend.leaveAlternateScreen()
        backend.disableRawMode()
        #expect(backend.callLog == [
            "enableRawMode", "enterAlternateScreen", "hideCursor", "enableMouse",
            "disableMouse", "showCursor", "leaveAlternateScreen", "disableRawMode",
        ])
    }

    @Test("a new backend has logged nothing")
    func startsEmpty() {
        #expect(TestBackend(width: 1, height: 1).callLog.isEmpty)
    }

    @Test("writing and reading a size are not lifecycle calls")
    func notEverything() {
        let backend = TestBackend(width: 4, height: 2)
        backend.write("hello")
        _ = backend.terminalSize()
        #expect(backend.callLog.isEmpty)
    }
}
