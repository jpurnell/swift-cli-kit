// OSSignalsTests.swift
// SwiftCLIKit
// The OS-backed signal source: a real SIGTERM is seen as a quit, and closing puts the previous handlers back. These touch the
// process's signal handlers, so they run one at a time.

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
import Testing
@testable import SwiftCLIKit

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

@Suite("OSSignals", .serialized)
struct OSSignalsTests {

    /// Whether `condition` becomes true within about five seconds of real time (signal delivery is up to the OS, and a busy machine
    /// delays it, so a count of yields is not a bound).
    func eventually(_ condition: @autoclosure () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))   // silent: polling; cancellation just ends the wait
        }
        return condition()
    }

    private typealias Handler = @convention(c) (Int32) -> Void

    private func address(_ handler: Handler?) -> Int {
        guard let handler else { return 0 }
        return Int(bitPattern: unsafeBitCast(handler, to: UnsafeRawPointer.self))
    }

    @Test("nothing is pending until a signal arrives")
    func quietAtStart() {
        let signals = OSSignals()
        defer { signals.close() }
        #expect(signals.poll() == nil)
    }

    @Test("a real SIGTERM is seen as one quit request, then forgotten")
    func sigterm() async {
        let signals = OSSignals()
        defer { signals.close() }
        kill(getpid(), SIGTERM)
        #expect(await eventually(signals.poll() == .quit))
        #expect(signals.poll() == nil)
    }

    @Test("closing puts back a handler that was ignoring the signal (SIG_IGN), not the default")
    func restoresIgnore() {
        let original = signal(SIGHUP, SIG_IGN)            // SIGHUP is ignored; remember what it was before
        defer { _ = signal(SIGHUP, original) }
        let signals = OSSignals()
        signals.close()
        let afterClose = signal(SIGHUP, SIG_IGN)           // what is in place now, and leave it ignored
        #expect(address(afterClose) == address(SIG_IGN))
    }

    @Test("closing puts back the default handler when that is what was there")
    func restoresDefault() {
        let original = signal(SIGHUP, SIG_DFL)
        defer { _ = signal(SIGHUP, original) }
        let signals = OSSignals()
        signals.close()
        let afterClose = signal(SIGHUP, SIG_DFL)
        #expect(address(afterClose) == 0)
    }

    @Test("closing puts back a handler of the app's own")
    func restoresOwn() {
        let own: Handler = { _ in }
        let original = signal(SIGHUP, own)
        defer { _ = signal(SIGHUP, original) }
        let signals = OSSignals()
        signals.close()
        let afterClose = signal(SIGHUP, SIG_DFL)
        #expect(address(afterClose) == address(own))
    }

    @Test("closing twice is harmless")
    func closeTwice() {
        let signals = OSSignals()
        signals.close()
        signals.close()
        #expect(signals.poll() == nil)
    }
}
#endif
