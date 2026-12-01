// TerminalBackend.swift
// SwiftCLIKit
// Created by Justin Purnell on 2026-04-10.

import Foundation

/// Protocol abstracting terminal I/O so apps can run on different backends
/// (real terminal, test backend, SSH channel, WASM/xterm.js).
public protocol TerminalBackend: Sendable {
    /// Enter raw mode (disable echo, line buffering).
    func enableRawMode() throws
    /// Restore original terminal mode.
    func disableRawMode()
    /// Read the next key from input. Blocks until available. Returns nil on EOF.
    func readKey() -> Key?
    /// The next key from input, waiting for one without blocking a thread where the backend can.
    ///
    /// The default calls ``readKey()``. A backend whose input is pushed to it, such as an SSH
    /// channel, implements this to wait for its next decoded key.
    /// - Returns: The key, or `nil` at end of input or when the calling task is cancelled.
    func nextKey() async -> Key?
    /// Query the current terminal dimensions.
    func terminalSize() -> TerminalSize
    /// Write a string to the terminal output.
    func write(_ string: String)
    /// Enter the alternate screen buffer.
    func enterAlternateScreen()
    /// Leave the alternate screen buffer.
    func leaveAlternateScreen()
    /// Enable mouse tracking.
    func enableMouse()
    /// Disable mouse tracking.
    func disableMouse()
    /// Hide the cursor.
    func hideCursor()
    /// Show the cursor.
    func showCursor()

    /// Resize notifications, or `nil` (the default) if this backend has none, in which case the ``App`` runtime polls
    /// ``terminalSize()`` and notices a change itself.
    var resizes: AsyncStream<TerminalSize>? { get }

    /// Called by the ``App`` runtime with each frame it has just written, so a backend that wants the whole frame (a test
    /// backend recording its screen, a backend that is not a terminal) can have it. The default does nothing.
    func present(_ buffer: CellBuffer)

    /// Learns the terminal's default colours, once, before the ``App`` runtime starts reading input; `nil` (the default) if this
    /// backend cannot or does not. The runtime delivers the answer as ``Event/terminalColors(_:)`` before the first frame.
    func detectTerminalColors() async -> TerminalColors?

    /// Changes in the terminal's colours while the app runs, each delivered as ``Event/terminalColors(_:)``; `nil` (the default) if
    /// there are none. Read once.
    var terminalColorChanges: AsyncStream<TerminalColors>? { get }
}

extension TerminalBackend {
    /// No resize stream: the runtime polls ``terminalSize()``.
    public var resizes: AsyncStream<TerminalSize>? { nil }

    /// Does nothing.
    public func present(_ buffer: CellBuffer) {}

    /// Detects nothing.
    public func detectTerminalColors() async -> TerminalColors? { nil }

    /// No changes are reported.
    public var terminalColorChanges: AsyncStream<TerminalColors>? { nil }

    /// Answers from ``readKey()``, which may block the calling thread until a key arrives.
    /// - Returns: The key, or `nil` at end of input.
    public func nextKey() async -> Key? {
        readKey()
    }
}
