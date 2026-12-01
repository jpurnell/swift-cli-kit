// TTYQueryChannel.swift
// SwiftCLIKit
//
// A terminal reached through its file descriptor (`/dev/tty` by default), with the terminal's settings changed for the exchange and
// always put back. POSIX only.

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Why a ``TTYQueryChannel`` could not write or read.
public enum TTYQueryError: Error, Sendable, Equatable {
    /// The channel has been closed.
    case closed
    /// Writing failed with this `errno`.
    case writeFailed(Int32)
    /// The terminal went away (`0`), or reading failed with this `errno`.
    case readFailed(Int32)
}

/// A real terminal as a ``TerminalQueryChannel``.
///
/// While it is open the terminal is not echoing and not line-buffering, so a reply is read as it arrives and is not shown on screen.
/// **The terminal's settings are put back when ``close()`` is called, and again when the channel is released**, whichever of them
/// happens first, once. Pending input is not discarded.
///
/// ```swift
/// if let channel = TTYQueryChannel() {                 // nil when there is no terminal to ask
///     let colors = await TerminalColors.detect(channel: channel)
///     channel.close()
/// }
/// ```
public final class TTYQueryChannel: TerminalQueryChannel, Sendable {

    private struct State {
        var descriptor: Int32
        var saved: termios
        var ownsDescriptor: Bool
        var isOpen: Bool
    }

    private let state: LockedState<State>

    /// Opens `/dev/tty`. `nil` if the process has no controlling terminal.
    public convenience init?() {
        let descriptor = open("/dev/tty", O_RDWR | O_NOCTTY)
        guard descriptor >= 0 else { return nil }
        self.init(fileDescriptor: descriptor, ownsDescriptor: true)
    }

    /// Uses an open terminal descriptor. `nil` if it is not a terminal.
    ///
    /// - Parameters:
    ///   - fileDescriptor: The terminal.
    ///   - ownsDescriptor: Whether ``close()`` should also close the descriptor. Defaults to `false`: the caller keeps it.
    public init?(fileDescriptor: Int32, ownsDescriptor: Bool = false) {
        var saved = termios()
        guard tcgetattr(fileDescriptor, &saved) == 0 else {
            if ownsDescriptor { _ = Foundation.close(fileDescriptor) }
            return nil
        }
        var changed = saved
        changed.c_lflag &= ~tcflag_t(ICANON | ECHO)
        // Return at once with whatever is there: waiting is done by polling, not by the driver.
        withUnsafeMutableBytes(of: &changed.c_cc) { codes in
            codes[Int(VMIN)] = 0
            codes[Int(VTIME)] = 0
        }
        // TCSANOW: do not flush what the person has already typed.
        guard tcsetattr(fileDescriptor, TCSANOW, &changed) == 0 else {
            if ownsDescriptor { _ = Foundation.close(fileDescriptor) }
            return nil
        }
        state = LockedState(State(descriptor: fileDescriptor, saved: saved, ownsDescriptor: ownsDescriptor, isOpen: true))
    }

    deinit {
        close()
    }

    /// Puts the terminal's settings back, and closes the descriptor if this channel opened it. Does nothing if already closed.
    public func close() {
        let finished = state.withLock { state -> State? in
            guard state.isOpen else { return nil }
            state.isOpen = false
            return state
        }
        guard var closing = finished else { return }
        _ = tcsetattr(closing.descriptor, TCSANOW, &closing.saved)   // best effort: a terminal that has gone cannot be restored
        if closing.ownsDescriptor { _ = Foundation.close(closing.descriptor) }
    }

    /// Writes all of `bytes` to the terminal, throwing ``TTYQueryError/writeFailed(_:)`` if it cannot.
    public func write(_ bytes: [UInt8]) throws {
        let descriptor = try openDescriptor()
        // FileHandle writes the whole buffer (retrying partial writes and EINTR); the channel keeps ownership of the descriptor.
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        do {
            try handle.write(contentsOf: Data(bytes))
        } catch {
            throw TTYQueryError.writeFailed(errno)
        }
    }

    /// Waits up to `timeout` for the terminal to send something and returns what arrived (empty if nothing did).
    public func read(timeout: Duration) async throws -> [UInt8] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let descriptor = try openDescriptor()
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, 0)
            let events = ready > 0 ? poller.revents : 0
            var buffer = [UInt8](repeating: 0, count: 256)
            if events & Int16(POLLNVAL) != 0 {
                // macOS does not support poll(2) on /dev/tty and reports the descriptor invalid, which once made every real terminal
                // look as if it had gone away (measured by running the probe in tmux, 2026-11-30). Read it directly: the terminal
                // is set to return at once (VMIN 0, VTIME 0), so an empty read only means nothing has arrived yet.
                let count = Foundation.read(descriptor, &buffer, buffer.count)
                if count > 0 { return Array(buffer[..<count]) }
                if count < 0, errno != EAGAIN, errno != EINTR { throw TTYQueryError.readFailed(errno) }
            } else if events & Int16(POLLIN | POLLHUP | POLLERR) != 0 {
                let count = Foundation.read(descriptor, &buffer, buffer.count)
                if count > 0 { return Array(buffer[..<count]) }
                // Readable (or hung up) but nothing to read: the terminal has gone away.
                if count == 0 || (errno != EAGAIN && errno != EINTR) { throw TTYQueryError.readFailed(count == 0 ? 0 : errno) }
            }
            try await Task.sleep(for: .milliseconds(2))
        }
        return []
    }

    private func openDescriptor() throws -> Int32 {
        try state.withLock { state in
            guard state.isOpen else { throw TTYQueryError.closed }
            return state.descriptor
        }
    }
}
#endif
