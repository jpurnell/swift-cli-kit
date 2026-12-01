// TerminalSession.swift
// SwiftCLIKit
//
// Setting a terminal up for an app and putting it back. The App runtime opens one, and closes it on every way out: quit,
// cancellation, a thrown error, end of input, a signal.

import Foundation

/// A terminal prepared for a full-screen app, and the one place that puts it back.
///
/// ``open()`` enters raw mode, switches to the alternate screen and hides the cursor (and turns mouse tracking on, if asked);
/// ``close()`` undoes that in reverse. Closing happens once however many times it is called, never throws, and does nothing for
/// a session that was never opened, so it is safe to call from every exit path.
///
/// ``suspend()`` and ``resume()`` do the same two halves for a Ctrl-Z: the terminal is put back before the process stops and set up
/// again when it continues.
///
/// - Note: ``RealBackend`` enters raw mode when it is created, so its first `enableRawMode()` finds it done; it restores and re-enters
///   raw mode on `disableRawMode()` and `enableRawMode()`, which is what a suspend needs.
final class TerminalSession: Sendable {
    private enum State { case closed, open, suspended }

    private let backend: any TerminalBackend
    private let mouse: Bool
    private let state = LockedState(State.closed)

    /// Prepares a session on `backend`. Nothing is done to the terminal until ``open()``.
    init(backend: any TerminalBackend, mouse: Bool) {
        self.backend = backend
        self.mouse = mouse
    }

    /// Sets the terminal up. If raw mode cannot be entered the error is thrown and nothing else is done, so there is nothing to
    /// restore.
    func open() throws {
        try setUp()
        state.withLock { $0 = .open }
    }

    /// Puts the terminal back, once. Does nothing if the session is not open (including one that is suspended: it is already
    /// back).
    func close() {
        let wasOpen = state.withLock { current -> Bool in
            let was = current == .open
            current = .closed
            return was
        }
        guard wasOpen else { return }
        tearDown()
    }

    /// Puts the terminal back as the shell expects it, keeping the session so ``resume()`` can set it up again. Does nothing unless
    /// the session is open.
    func suspend() {
        let wasOpen = state.withLock { current -> Bool in
            guard current == .open else { return false }
            current = .suspended
            return true
        }
        guard wasOpen else { return }
        tearDown()
    }

    /// Sets the terminal up again after ``suspend()``. Does nothing unless the session is suspended. If raw mode cannot be entered
    /// the error is thrown and the terminal stays as ``suspend()`` left it (restored); the session is then still suspended, and
    /// closing it does nothing.
    func resume() throws {
        let isSuspended = state.withLock { $0 == .suspended }
        guard isSuspended else { return }
        try setUp()
        state.withLock { current in
            if current == .suspended { current = .open }
        }
    }

    private func setUp() throws {
        try backend.enableRawMode()
        backend.enterAlternateScreen()
        backend.hideCursor()
        if mouse { backend.enableMouse() }
    }

    private func tearDown() {
        backend.showCursor()
        backend.leaveAlternateScreen()
        if mouse { backend.disableMouse() }
        backend.disableRawMode()
    }
}
