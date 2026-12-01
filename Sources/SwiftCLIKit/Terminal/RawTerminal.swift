// RawTerminal.swift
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

/// Puts a file descriptor into raw (unbuffered, no-echo) terminal mode and restores
/// the original settings on deallocation.
///
/// Works with real terminals and pipes alike -- if the descriptor is not a TTY,
/// raw mode is skipped but `readByte()` still functions.
///
/// ```swift
/// // Pipe-based usage (e.g. for testing):
/// let pipe = Pipe()
/// pipe.fileHandleForWriting.write(Data([0x41]))  // 'A'
/// pipe.fileHandleForWriting.closeFile()
/// let terminal = RawTerminal(fileDescriptor: pipe.fileHandleForReading.fileDescriptor)
/// let byte = terminal.readByte()  // Optional(65)
/// ```
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
private struct RawTerminalState: Sendable {
    var originalTermios: termios?
    var rawModeActive: Bool = false
}
#endif

/// A low-level terminal handle that enables raw (non-canonical) mode on a file descriptor.
///
/// Use `RawTerminal` to disable line buffering and echo so your application receives
/// each keystroke immediately. The original terminal settings are restored on deinitialization.
public final class RawTerminal: Sendable {
    private let fd: Int32
    private let ownsDescriptor: Bool
    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
    private let state: LockedState<RawTerminalState>
    #endif

    /// Creates a raw terminal wrapping the given file descriptor.
    ///
    /// The descriptor is duplicated so the caller may close the original freely.
    /// On a real TTY, raw mode is activated immediately and reversed in `deinit`.
    /// - Parameter fileDescriptor: The POSIX file descriptor to read from (default: STDIN).
    public init(fileDescriptor: Int32 = 0) {  // STDIN_FILENO = 0
        let dupFd = dup(fileDescriptor)
        if dupFd >= 0 {
            self.fd = dupFd
            self.ownsDescriptor = true
        } else {
            self.fd = fileDescriptor
            self.ownsDescriptor = false
        }
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        var initial = RawTerminalState()
        var original = termios()
        if tcgetattr(fd, &original) == 0 {
            initial.originalTermios = original
            var raw = original
            cfmakeraw(&raw)
            if tcsetattr(fd, TCSAFLUSH, &raw) == 0 {
                initial.rawModeActive = true
            }
        }
        self.state = LockedState(initial)
        #endif
    }

    deinit {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        state.withLock { s in
            if var original = s.originalTermios {
                tcsetattr(fd, TCSAFLUSH, &original)
            }
        }
        #endif
        if ownsDescriptor {
            close(fd)
        }
    }

    /// Puts the terminal back to the settings it had before raw mode, which is what a shell expects (for a Ctrl-Z: the shell must find
    /// a normal terminal). Does nothing if raw mode is not active. ``enterRawMode()`` undoes it.
    func leaveRawMode() {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        state.withLock { current in
            guard current.rawModeActive, var original = current.originalTermios else { return }
            if tcsetattr(fd, TCSAFLUSH, &original) == 0 { current.rawModeActive = false }
        }
        #endif
    }

    /// Enters raw mode again after ``leaveRawMode()``; input typed meanwhile is discarded. Returns whether raw mode is active
    /// afterwards, and `true` for a descriptor that is not a terminal, which has no settings to change.
    @discardableResult
    func enterRawMode() -> Bool {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        return state.withLock { current -> Bool in
            guard let original = current.originalTermios else { return true }
            if current.rawModeActive { return true }
            var raw = original
            cfmakeraw(&raw)
            guard tcsetattr(fd, TCSAFLUSH, &raw) == 0 else { return false }
            current.rawModeActive = true
            return true
        }
        #else
        return true
        #endif
    }

    /// The descriptor bytes are read from, for waiting on it with `poll(2)`.
    var fileDescriptor: Int32 { fd }

    /// Reads a single byte from the underlying file descriptor, blocking until available.
    /// - Returns: The byte read, or `nil` on EOF or error.
    public func readByte() -> UInt8? {
        var byte: UInt8 = 0
        let count = read(fd, &byte, 1)
        guard count == 1 else { return nil }
        return byte
    }

    /// Whether raw terminal mode was successfully activated.
    public var isRawMode: Bool {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        return state.withLock { $0.rawModeActive }
        #else
        return false
        #endif
    }
}
