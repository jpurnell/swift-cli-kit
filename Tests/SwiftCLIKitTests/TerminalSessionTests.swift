// TerminalSessionTests.swift
// SwiftCLIKit
// Setting the terminal up and putting it back (RED first). "A runtime that leaves the user's terminal in raw mode is the failure
// to prevent." Design: project/plans/proposals/2026-11-26_AppRuntime.md §4 step 1 and 6, §10.

import Testing
@testable import SwiftCLIKit

/// A backend whose raw mode cannot be entered, logging what is called on it.
private final class RefusingBackend: TerminalBackend, Sendable {
    struct Refused: Error {}
    let log = Recorder<String>()
    func enableRawMode() throws { log.append("enableRawMode"); throw Refused() }
    func disableRawMode() { log.append("disableRawMode") }
    func readKey() -> Key? { nil }
    func terminalSize() -> TerminalSize { TerminalSize(columns: 4, rows: 2) }
    func write(_ string: String) {}
    func enterAlternateScreen() { log.append("enterAlternateScreen") }
    func leaveAlternateScreen() { log.append("leaveAlternateScreen") }
    func enableMouse() { log.append("enableMouse") }
    func disableMouse() { log.append("disableMouse") }
    func hideCursor() { log.append("hideCursor") }
    func showCursor() { log.append("showCursor") }
}

@Suite("TerminalSession")
struct TerminalSessionTests {

    @Test("opening enters raw mode, then the alternate screen, then hides the cursor")
    func opens() throws {
        let backend = TestBackend(width: 8, height: 2)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        #expect(backend.callLog == ["enableRawMode", "enterAlternateScreen", "hideCursor"])
    }

    @Test("with mouse, tracking is turned on last")
    func opensWithMouse() throws {
        let backend = TestBackend(width: 8, height: 2)
        try TerminalSession(backend: backend, mouse: true).open()
        #expect(backend.callLog == ["enableRawMode", "enterAlternateScreen", "hideCursor", "enableMouse"])
    }

    @Test("closing undoes it in reverse: cursor, alternate screen, then raw mode")
    func closes() throws {
        let backend = TestBackend(width: 8, height: 2)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.close()
        #expect(backend.callLog == [
            "enableRawMode", "enterAlternateScreen", "hideCursor",
            "showCursor", "leaveAlternateScreen", "disableRawMode",
        ])
    }

    @Test("with mouse, closing turns tracking off before leaving raw mode")
    func closesWithMouse() throws {
        let backend = TestBackend(width: 8, height: 2)
        let session = TerminalSession(backend: backend, mouse: true)
        try session.open()
        session.close()
        #expect(Array(backend.callLog.suffix(4)) == ["showCursor", "leaveAlternateScreen", "disableMouse", "disableRawMode"])
    }

    @Test("closing twice restores once")
    func closeIsOnce() throws {
        let backend = TestBackend(width: 8, height: 2)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.close()
        session.close()
        #expect(backend.callLog.filter { $0 == "disableRawMode" }.count == 1)
        #expect(backend.callLog.filter { $0 == "showCursor" }.count == 1)
    }

    @Test("closing a session that was never opened does nothing")
    func closeWithoutOpen() {
        let backend = TestBackend(width: 8, height: 2)
        TerminalSession(backend: backend, mouse: false).close()
        #expect(backend.callLog.isEmpty)
    }

    @Test("when raw mode cannot be entered, the error is thrown, nothing else is set up, and closing restores nothing")
    func refused() {
        let backend = RefusingBackend()
        let session = TerminalSession(backend: backend, mouse: true)
        #expect(throws: RefusingBackend.Refused.self) { try session.open() }
        session.close()
        #expect(backend.log.values == ["enableRawMode"])
    }

    @Test("a session can be opened again after it is closed")
    func reopen() throws {
        let backend = TestBackend(width: 8, height: 2)
        let session = TerminalSession(backend: backend, mouse: false)
        try session.open()
        session.close()
        try session.open()
        session.close()
        #expect(backend.callLog.filter { $0 == "enableRawMode" }.count == 2)
        #expect(backend.callLog.filter { $0 == "disableRawMode" }.count == 2)
    }
}
