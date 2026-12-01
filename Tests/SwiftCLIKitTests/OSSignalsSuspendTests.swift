// OSSignalsSuspendTests.swift
// SwiftCLIKit: SIGTSTP and SIGCONT as requests (RED first). The handler only sets a flag, so raising the signal in-process is safe:
// it records the request and does not stop the test process.

import Testing
import Foundation
@testable import SwiftCLIKit

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#else
import Musl
#endif

// These are in the OSSignals suite (an extension), not a suite of their own: the signal flags are process-wide, and only tests in one
// serialized suite are kept from running at the same time as each other.
extension OSSignalsTests {

    /// Gives the OS time to deliver signals sent to this process: delivery is asynchronous, so a poll straight after `kill` can find nothing.
    private func letSignalsArrive() async {
        try? await Task.sleep(for: .milliseconds(1000))   // silent: waiting for the OS to deliver a signal; cancellation just ends the wait
    }

    @Test("SIGTSTP is a suspend request, and it is reported once")
    func tstp() async {
        let signals = OSSignals()
        defer { signals.close() }
        raise(SIGTSTP)
        #expect(await eventually(signals.poll() == .suspend))
        #expect(signals.poll() == nil)
    }

    @Test("SIGCONT is a resume request")
    func cont() async {
        let signals = OSSignals()
        defer { signals.close() }
        raise(SIGCONT)
        #expect(await eventually(signals.poll() == .resume))
        #expect(signals.poll() == nil)
    }

    @Test("when several are pending, quit comes first, then suspend, then resume")
    func priority() async {
        let signals = OSSignals()
        defer { signals.close() }
        // One at a time, each given time to arrive: a stop signal being generated discards a SIGCONT that has not been delivered yet
        // (POSIX), so sending them back to back can lose the continue before its handler has run.
        raise(SIGCONT)
        await letSignalsArrive()
        raise(SIGTSTP)
        await letSignalsArrive()
        raise(SIGTERM)
        await letSignalsArrive()
        #expect(signals.poll() == .quit)
        #expect(signals.poll() == .suspend)
        #expect(signals.poll() == .resume)
        #expect(signals.poll() == nil)
    }

    @Test("closing puts the previous handlers back, so a later SIGCONT is recorded only by a live handler")
    func closeRestores() async {
        let first = OSSignals()
        first.close()
        let again = OSSignals()
        defer { again.close() }
        raise(SIGCONT)
        #expect(await eventually(again.poll() == .resume))
    }
}
#endif

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
// Two apps running in one process (a test suite runs several) share the process's signal handlers: each hears every signal, and the
// handlers are put back only when the last of them closes.
extension OSSignalsTests {

    @Test("two sources both hear one signal")
    func bothHear() async {
        let first = OSSignals()
        let second = OSSignals()
        defer { first.close(); second.close() }
        raise(SIGTERM)
        #expect(await eventually(first.poll() == .quit))
        #expect(await eventually(second.poll() == .quit))
        #expect(first.poll() == nil)
        #expect(second.poll() == nil)
    }

    @Test("closing one source leaves the handlers in place for the other")
    func firstCloseKeepsHandlers() async {
        let first = OSSignals()
        let second = OSSignals()
        first.close()
        defer { second.close() }
        raise(SIGTERM)                                   // would end the process if the handler had gone
        #expect(await eventually(second.poll() == .quit))
    }

    @Test("a signal sent before a source was made is not heard by it")
    func oldSignalsAreNotHeard() async {
        let early = OSSignals()
        raise(SIGCONT)
        #expect(await eventually(early.poll() == .resume))
        let late = OSSignals()
        defer { early.close(); late.close() }
        #expect(late.poll() == nil)
    }

    @Test("the last close puts the original handler back, and an earlier close does not")
    func lastCloseRestores() {
        let original = signal(SIGHUP, ownHandler)          // an app's own handler, in place before any source exists
        defer { _ = signal(SIGHUP, original) }
        let first = OSSignals()
        let second = OSSignals()
        first.close()
        let whileOneRemains = signal(SIGHUP, nil)
        #expect(address(whileOneRemains) != address(ownHandler))   // ours is still in place for the second source
        _ = signal(SIGHUP, whileOneRemains)
        second.close()
        let afterLast = signal(SIGHUP, nil)
        #expect(address(afterLast) == address(ownHandler))
        _ = signal(SIGHUP, afterLast)
    }

    private func address(_ handler: (@convention(c) (Int32) -> Void)?) -> Int {
        guard let handler else { return 0 }
        return Int(bitPattern: unsafeBitCast(handler, to: UnsafeRawPointer.self))
    }
}

/// A handler of an app's own, to tell it from the runtime's.
private func ownHandler(_ signal: Int32) {}
#endif
