// PTYHarness.swift
// SwiftCLIKit
// A scripted pseudo-terminal for tests: the app side is the slave, the test plays the terminal on the master. Uses posix_openpt,
// grantpt, unlockpt and ptsname. macOS only: Swift's Glibc does not expose them, so on Linux these tests are not compiled and the
// terminal channel's settings restore is not tested there (the channel itself builds).

#if canImport(Darwin)
import Foundation
@testable import SwiftCLIKit
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A master/slave pseudo-terminal pair.
final class PTYPair: Sendable {
    let master: Int32
    let slave: Int32
    private let masterOpen = LockedState(true)

    init?() {
        let m = posix_openpt(O_RDWR | O_NOCTTY)
        guard m >= 0, grantpt(m) == 0, unlockpt(m) == 0, let name = ptsname(m) else { return nil }
        let s = open(name, O_RDWR | O_NOCTTY)
        guard s >= 0 else {
            close(m)
            return nil
        }
        master = m
        slave = s
    }

    deinit {
        closeMaster()
        close(slave)
    }

    /// The slave's terminal settings right now.
    func slaveSettings() -> termios? {
        var settings = termios()
        return tcgetattr(slave, &settings) == 0 ? settings : nil
    }

    /// What the app wrote, as the terminal sees it, waiting up to `timeout` for at least `count` bytes.
    func readFromApp(atLeast count: Int, timeout: Duration = .seconds(2)) async -> [UInt8] {
        var collected: [UInt8] = []
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while collected.count < count, clock.now < deadline {
            var buffer = [UInt8](repeating: 0, count: 256)
            var poller = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            if poll(&poller, 1, 0) > 0 {
                let n = read(master, &buffer, buffer.count)
                if n > 0 { collected.append(contentsOf: buffer[..<n]) } else { break }
            } else {
                try? await Task.sleep(for: .milliseconds(2))   // silent: a test helper's wait; cancellation just ends it
            }
        }
        return collected
    }

    /// Sends `bytes` to the app, as the terminal answering.
    func answer(_ bytes: [UInt8]) {
        guard masterOpen.withLock({ $0 }) else { return }
        try? FileHandle(fileDescriptor: master, closeOnDealloc: false).write(contentsOf: Data(bytes))   // silent: a test helper; a closed terminal just drops the answer
    }

    /// Closes the terminal's end: the app's end sees the terminal go away.
    func closeMaster() {
        let wasOpen = masterOpen.withLock { open -> Bool in
            let was = open
            open = false
            return was
        }
        if wasOpen { close(master) }
    }
}

/// Whether two sets of terminal settings are the same, in every field the channel could have changed.
///
/// One bit is ignored: on Darwin the kernel itself sets `PENDIN` (0x20000000, "retype pending input at the next read") when canonical
/// mode is switched off and on again, so settings read back after a restore carry it even though the saved ones did not. A user
/// process cannot clear it, and it is not something a channel changes. Found by printing the fields after a restore that otherwise
/// matched (an earlier guess that it was `NOKERNINFO` was wrong: that bit is 0x02000000).
func sameSettings(_ a: termios, _ b: termios) -> Bool {
    var x = a
    var y = b
    #if canImport(Darwin)
    let kernelManaged = tcflag_t(PENDIN)
    #else
    let kernelManaged: tcflag_t = 0
    #endif
    return a.c_iflag == b.c_iflag && a.c_oflag == b.c_oflag && a.c_cflag == b.c_cflag
        && (a.c_lflag & ~kernelManaged) == (b.c_lflag & ~kernelManaged)
        && memcmp(&x.c_cc, &y.c_cc, MemoryLayout.size(ofValue: x.c_cc)) == 0
}
#endif
