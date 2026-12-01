// Signals.swift
// SwiftCLIKit
//
// How the App runtime hears that the OS wants it to stop. A signal handler may do almost nothing (it cannot take a lock or
// allocate), so it sets a flag and the runtime polls the flag on its own clock.

import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// What the OS has asked of the app.
enum SignalRequest: Sendable, Equatable {
    /// Stop: SIGINT, SIGTERM or SIGHUP.
    case quit
    /// Step aside: SIGTSTP (Ctrl-Z where the terminal still turns it into a signal, or `kill -TSTP`). The runtime puts the terminal
    /// back, asks the source to stop the process, and sets the terminal up again once it continues.
    case suspend
    /// The process was continued: SIGCONT. If the runtime stopped the process itself it has already resumed; if something else
    /// stopped it (`kill -STOP`), the screen may have been used meanwhile and is drawn again.
    case resume
}

/// Where the runtime learns of a ``SignalRequest``. Tests supply their own; a real run uses ``OSSignals``.
protocol SignalSource: Sendable {
    /// The pending request, if any, and forgets it.
    func poll() -> SignalRequest?
    /// Whether this process can be suspended at all, asked before anything is torn down. The default says yes (a test source).
    ///
    /// The real source says no when nothing could resume the process: it is not the foreground job of a terminal, or it is the
    /// session leader (which is what `ssh -t host command` makes of a command: there is no shell with job control in that session).
    func canSuspend() -> Bool
    /// Stops the process until it is continued, and returns when it has been. The terminal has already been put back when this
    /// is called. The default does nothing (a test, or a platform with no job control).
    func stopProcess()
}

extension SignalSource {
    func canSuspend() -> Bool { true }
    func stopProcess() {}
}

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)

/// A C signal handler, as the platform spells it.
private typealias SignalHandler = @convention(c) (Int32) -> Void

/// The one word a signal handler writes. `sig_atomic_t` is the type POSIX gives for exactly this.
// Justification: the pointer is allocated once and only ever read or written as a single sig_atomic_t, which POSIX defines as safe from a handler.
private struct SignalCounter: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<sig_atomic_t>
    var value: sig_atomic_t { pointer.pointee }
}

private func makeCounter() -> SignalCounter {
    let pointer = UnsafeMutablePointer<sig_atomic_t>.allocate(capacity: 1)
    pointer.initialize(to: 0)
    return SignalCounter(pointer: pointer)
}

// How many times each kind of signal has arrived, ever. A source remembers the counts it has seen, so every source hears every signal
// and none can take another's.
private let quitCounter = makeCounter()
private let suspendCounter = makeCounter()
private let resumeCounter = makeCounter()

private func recordQuitSignal(_ signal: Int32) {
    quitCounter.pointer.pointee &+= 1
}

private func recordSuspendSignal(_ signal: Int32) {
    suspendCounter.pointer.pointee &+= 1
}

private func recordResumeSignal(_ signal: Int32) {
    resumeCounter.pointer.pointee &+= 1
}

/// The process's signal handlers, installed by the first ``OSSignals`` and put back by the last: several apps running in one process
/// (a test suite runs many) share them, and one closing must not take the handlers from the others.
private enum SharedHandlers {
    private static let handlers: [(number: Int32, handler: SignalHandler)] = [
        (SIGINT, recordQuitSignal), (SIGTERM, recordQuitSignal), (SIGHUP, recordQuitSignal),
        (SIGTSTP, recordSuspendSignal), (SIGCONT, recordResumeSignal),
    ]

    private struct State {
        var users = 0
        /// The handler each signal had before, as an address: 0 is SIG_DFL, 1 is SIG_IGN, anything else a function. Not stored as
        /// optional function pointers: SIG_IGN's address collides with how Swift encodes a nested optional, and a dictionary of them
        /// silently lost it.
        var saved: [Int32: Int] = [:]
    }

    private static let state = LockedState(State())

    static func acquire() {
        state.withLock { current in
            if current.users == 0 {
                for (number, handler) in handlers {
                    let old: SignalHandler? = signal(number, handler)
                    current.saved[number] = Int(bitPattern: unsafeBitCast(old, to: UnsafeRawPointer?.self))
                }
            }
            current.users += 1
        }
    }

    static func release() {
        state.withLock { current in
            guard current.users > 0 else { return }
            current.users -= 1
            guard current.users == 0 else { return }
            for (number, address) in current.saved {
                let handler = unsafeBitCast(UnsafeRawPointer(bitPattern: address), to: SignalHandler?.self)
                _ = signal(number, handler)
            }
            current.saved.removeAll()
        }
    }

    /// Puts the runtime's SIGTSTP handler back after the process has been stopped with the default action.
    static func reinstallSuspendHandler() {
        _ = signal(SIGTSTP, recordSuspendSignal)
    }
}

/// Interrupt, terminate, stop and continue signals from the OS, as a ``SignalSource``.
///
/// Making one takes a share in flag-setting handlers for SIGINT, SIGTERM, SIGHUP, SIGTSTP and SIGCONT (installed by the first, put
/// back by the last to ``close()``). A handler only counts its signal, so it is safe in a signal context; ``poll()`` compares the counts
/// with the ones this source has seen, quit before suspend before resume, so every source hears every signal sent after it was made.
final class OSSignals: SignalSource {
    private struct Seen {
        var quit: sig_atomic_t
        var suspend: sig_atomic_t
        var resume: sig_atomic_t
        var isClosed = false
    }

    private let seen: LockedState<Seen>

    /// Takes a share in the handlers.
    init() {
        SharedHandlers.acquire()
        seen = LockedState(Seen(quit: quitCounter.value, suspend: suspendCounter.value, resume: resumeCounter.value))
    }

    deinit {
        close()
    }

    func poll() -> SignalRequest? {
        seen.withLock { seen in
            if quitCounter.value != seen.quit {
                seen.quit = quitCounter.value
                return .quit
            }
            if suspendCounter.value != seen.suspend {
                seen.suspend = suspendCounter.value
                return .suspend
            }
            if resumeCounter.value != seen.resume {
                seen.resume = resumeCounter.value
                return .resume
            }
            return nil
        }
    }

    /// Whether the process could be resumed if it stopped: it is the foreground job of its controlling terminal, it is not the
    /// session leader (`ssh -t host command` runs the command as one, with no shell to resume it), and an earlier stop has not
    /// already been seen to do nothing.
    func canSuspend() -> Bool {
        guard !neverSuspends.withLock({ $0 }) else { return false }
        guard tcgetpgrp(STDIN_FILENO) == getpgrp() else { return false }
        return getsid(0) != getpid()
    }

    private let neverSuspends = LockedState(false)

    /// Stops the foreground process group, as the terminal driver would for Ctrl-Z, and returns when something continues it.
    ///
    /// The whole group, not only this process: `swift run` or a wrapper script in the same group must stop too, or the shell
    /// never sees a stopped job. The default SIGTSTP action is put back for the stop and the runtime's handler afterwards.
    ///
    /// If the kernel discards the stop (an orphaned process group, which ``canSuspend()`` cannot always see beforehand) the call
    /// returns at once with no SIGCONT having run; nothing will ever resume this process, so it is marked as one that cannot be
    /// suspended and later requests are ignored. The runtime has already put the terminal back and sets it up again, as after any
    /// resume.
    func stopProcess() {
        _ = signal(SIGTSTP, SIG_DFL)
        let continuesBefore = resumeCounter.value
        kill(0, SIGTSTP)
        SharedHandlers.reinstallSuspendHandler()
        // A real stop ends with a SIGCONT, whose handler has run by now; allow a moment for it, and for nothing else.
        var waited = 0
        while resumeCounter.value == continuesBefore, waited < 50 {
            usleep(1_000)
            waited += 1
        }
        if resumeCounter.value == continuesBefore { neverSuspends.withLock { $0 = true } }
        seen.withLock { seen in
            seen.suspend = suspendCounter.value
            seen.resume = resumeCounter.value
        }
    }

    /// Gives up this source's share of the handlers; the last one to do so puts back the handlers that were in place before. Does
    /// nothing if already closed.
    func close() {
        let wasOpen = seen.withLock { seen -> Bool in
            let was = !seen.isClosed
            seen.isClosed = true
            return was
        }
        if wasOpen { SharedHandlers.release() }
    }
}

#else

/// No signals on this platform: nothing ever asks the app to stop from outside.
final class OSSignals: SignalSource {
    init() {}
    func poll() -> SignalRequest? { nil }
    func close() {}
}

#endif
