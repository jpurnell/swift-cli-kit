// RealBackend.swift
// SwiftCLIKit
// Created by Justin Purnell on 2026-04-10.

import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// The default terminal backend using POSIX stdin/stdout.
///
/// Wraps ``RawTerminal``, ``KeyReader``, and ``AlternateScreen`` behind the
/// ``TerminalBackend`` protocol so the ``App`` runtime can drive a real terminal
/// session without knowing the concrete transport.
///
/// ```swift
/// let backend: any TerminalBackend = RealBackend()
/// try backend.enableRawMode()
/// backend.enterAlternateScreen()
/// // ... run event loop ...
/// backend.leaveAlternateScreen()
/// backend.disableRawMode()
/// ```
public final class RealBackend: TerminalBackend, Sendable {
    private let terminal: RawTerminal
    private let reader: KeyReader
    private let altScreenState: LockedState<AlternateScreen?>

    /// Creates a real backend that reads from stdin and writes to stdout.
    ///
    /// - Parameter detectsTerminalColors: Whether to find the terminal's colours when an ``App`` starts, and to report changes.
    ///   Off by default, because it takes terminal colour replies out of the key stream, and some terminals send Alt-] as `ESC ]`
    ///   (see ``KeyDecoder/recognizesColorReplies``). ``App/run(on:clock:mouse:)`` turns it on for the backend it creates itself.
    public init(detectsTerminalColors: Bool = false) {
        self.terminal = RawTerminal()
        self.reader = KeyReader(terminal: terminal, recognizesColorReplies: detectsTerminalColors)
        self.altScreenState = LockedState(nil)
        self.detectsColors = detectsTerminalColors
    }

    private let detectsColors: Bool

    /// Asks the terminal for its colours (OSC 10 and 11), if this backend was made to; see ``init(detectsTerminalColors:)``.
    public func detectTerminalColors() async -> TerminalColors? {
        guard detectsColors else { return nil }
        return await TerminalColors.detect()
    }

    /// Colour replies that arrive while the app runs (a late answer to the start-up query, or a later one), each resolved with the
    /// environment and reported whole. `nil` unless this backend was made to detect colours.
    public var terminalColorChanges: AsyncStream<TerminalColors>? {
        guard detectsColors else { return nil }
        let replies = reader.colorReplies
        return AsyncStream { continuation in
            let task = Task {
                var background: TerminalRGB?
                var foreground: TerminalRGB?
                for await reply in replies {
                    switch reply.target {
                    case .background: background = reply.color
                    case .foreground: foreground = reply.color
                    }
                    let queried = TerminalColors.QueryResult(background: background, foreground: foreground)
                    continuation.yield(TerminalColors.resolve(environment: ProcessInfo.processInfo.environment, queried: queried))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Enters raw mode.
    ///
    /// Raw mode is activated during ``RawTerminal`` initialization, so the first call finds it done; it is safe to call
    /// repeatedly, and re-enters raw mode after ``disableRawMode()``. Throws if the terminal refuses.
    public func enableRawMode() throws {
        // Done already by RawTerminal.init the first time; this is what re-enters raw mode after a suspend.
        guard terminal.enterRawMode() else { throw RawModeUnavailable() }
    }

    /// Restores the original terminal mode, so the shell finds a normal terminal; ``enableRawMode()`` enters raw mode again.
    ///
    /// Also done when the backend is released.
    public func disableRawMode() { terminal.leaveRawMode() }

    /// Reads and decodes the next key press, blocking until a byte is available.
    /// - Returns: The decoded ``Key``, or `nil` on EOF.
    public func readKey() -> Key? { reader.readKey() }

    /// The next key press, waiting without blocking a cooperative thread; `nil` at end of input
    /// or when the calling task is cancelled. See ``KeyReader/nextKey()``.
    /// - Returns: The decoded ``Key``, or `nil`.
    public func nextKey() async -> Key? { await reader.nextKey() }

    /// Queries the OS for the current terminal dimensions.
    /// - Returns: The current ``TerminalSize``.
    public func terminalSize() -> TerminalSize { TerminalSize.current() }

    /// Writes a string to stdout.
    /// - Parameter string: The text to write.
    public func write(_ string: String) {
        let bytes = Array(string.utf8)
        bytes.withUnsafeBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            // write(2) may transfer fewer bytes than asked, and does so
            // routinely once the write is larger than the terminal's buffer.
            // Ignoring the return value silently truncates the output, which
            // for a stream of escape sequences means a half-updated screen
            // with the previous frame still showing underneath — and it only
            // appears on full repaints, which is what makes it hard to place.
            var offset = 0
            while offset < ptr.count {
                #if canImport(Darwin)
                let written = Darwin.write(1, base + offset, ptr.count - offset)
                #elseif canImport(Glibc)
                let written = Glibc.write(1, base + offset, ptr.count - offset)
                #elseif canImport(Musl)
                let written = Musl.write(1, base + offset, ptr.count - offset)
                #endif
                if written > 0 {
                    offset += written
                    continue
                }
                // EINTR means a signal arrived mid-write; retry. Anything else
                // is a closed or broken stdout, and looping would spin forever.
                if written < 0 && errno == EINTR { continue }
                break
            }
        }
        // `fflush(nil)` rather than `fflush(stdout)`: on Glibc `stdout` is declared
        // `extern FILE *stdout`, a mutable global, so naming it is a strict-concurrency
        // error on Linux while Darwin imports it as immutable and says nothing. POSIX
        // defines a null stream as "flush every open output stream", which is at least as
        // strong as flushing this one — and the bytes above went out through write(2) on
        // fd 1, which stdio never buffered.
        fflush(nil)
    }

    /// Switches to the alternate screen buffer.
    public func enterAlternateScreen() {
        altScreenState.withLock { $0 = AlternateScreen() }
    }

    /// Restores the primary screen buffer.
    public func leaveAlternateScreen() {
        altScreenState.withLock { $0 = nil }  // deinit restores
    }

    /// Enables SGR extended mouse tracking.
    public func enableMouse() { write(MouseMode.enable) }

    /// Disables SGR extended mouse tracking.
    public func disableMouse() { write(MouseMode.disable) }

    /// Hides the cursor.
    public func hideCursor() { write(CursorControl.hide) }

    /// SIGWINCH, as a stream: one ``TerminalSize`` per resize, for as long as the stream is being read. Where the platform has no
    /// SIGWINCH it is `nil` and the runtime polls.
    public var resizes: AsyncStream<TerminalSize>? {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        return AsyncStream { continuation in
            let token = TerminalSize.onResize { continuation.yield($0) }
            // The token deregisters the handler when it is released; holding it here ties that to the stream's life.
            continuation.onTermination = { _ in withExtendedLifetime(token) {} }
        }
        #else
        return nil
        #endif
    }

    /// Shows the cursor.
    public func showCursor() { write(CursorControl.show) }
}

/// Raw mode could not be entered again, for example after a stop.
struct RawModeUnavailable: Error {}
