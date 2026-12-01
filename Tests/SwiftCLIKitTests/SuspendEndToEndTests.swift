// SuspendEndToEndTests.swift
// SwiftCLIKit: a real process, a real pseudo-terminal, a real Ctrl-Z. The playground (a real App.run on a RealBackend) is started on
// a pty; a 0x1A byte is typed; the process must stop, with the terminal put back; continued, it must set the terminal up again and
// draw; and 'q' must end it. macOS only (Swift's Glibc has no posix_openpt), and only when the playground has been built.

#if canImport(Darwin)
import Foundation
import Testing
import Darwin
@testable import SwiftCLIKit

private let playgroundURL: URL = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.appendingPathComponent(".build/debug/swiftclikit-playground")
}()

private let playgroundIsBuilt = FileManager.default.isExecutableFile(atPath: playgroundURL.path)

/// What a terminal receives, collected from the master side of a pty.
private final class Screen {
    private let master: Int32
    private(set) var text = ""
    init(master: Int32) { self.master = master }

    /// Reads whatever has arrived. Returns whether anything did.
    @discardableResult
    func drain(waiting milliseconds: Int32) -> Bool {
        var gotSome = false
        var poller = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        while poll(&poller, 1, milliseconds) > 0, poller.revents & Int16(POLLIN) != 0 {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(master, &buffer, buffer.count)
            guard count > 0 else { break }
            text += String(decoding: buffer[0..<count], as: UTF8.self)
            gotSome = true
        }
        return gotSome
    }

    /// Keeps reading until `marker` has arrived or about five seconds have passed.
    func wait(for marker: String) -> Bool {
        for _ in 0..<50 {
            if text.contains(marker) { return true }
            drain(waiting: 100)
        }
        return text.contains(marker)
    }

    func forget() { text = "" }
}

/// The kernel's state number for a process (`p_stat`: 2 running or sleeping, 4 stopped, 5 zombie), or nil if it cannot be read.
private func processState(_ pid: pid_t) -> Int32? {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return Int32(info.kp_proc.p_stat)
}

/// Waits up to about five seconds for the child to exit, and returns its wait status; nil if it did not.
private func exitStatus(_ pid: pid_t, screen: Screen) async -> Int32? {
    for _ in 0..<100 {
        screen.drain(waiting: 0)
        var status: Int32 = 0
        if waitpid(pid, &status, WNOHANG) == pid { return status }
        try? await Task.sleep(for: .milliseconds(50))   // silent: polling a child process; cancellation just ends the wait early
    }
    return nil
}

/// Starts `executable` with the pty's slave as its standard input, output and error, in the test's own process group.
private func spawn(_ executable: String, arguments: [String] = [], environment: [String], on pty: PTYPair) -> pid_t? {
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    for descriptor: Int32 in [0, 1, 2] { posix_spawn_file_actions_adddup2(&actions, pty.slave, descriptor) }
    var pid: pid_t = 0
    let status = environment.withCStrings { env in
        ([executable] + arguments).withCStrings { argv in
            posix_spawn(&pid, executable, &actions, nil, argv + [nil], env + [nil])
        }
    }
    return status == 0 ? pid : nil
}

/// Never leave a child behind, however a test ends: continue it if stopped, kill it, and collect it.
private func reap(_ pid: pid_t) {
    kill(pid, SIGCONT)
    kill(pid, SIGKILL)
    var ignored: Int32 = 0
    waitpid(pid, &ignored, 0)
}

@Suite("Ctrl-Z end to end", .enabled(if: playgroundIsBuilt))
struct SuspendEndToEndTests {

    private func pty() throws -> PTYPair {
        let pty = try #require(PTYPair())
        var size = winsize(ws_row: 30, ws_col: 100, ws_xpixel: 0, ws_ypixel: 0)
        #expect(ioctl(pty.master, UInt(TIOCSWINSZ), &size) == 0)
        return pty
    }

    @Test("with no job-control shell to resume it (no controlling terminal), Ctrl-Z is ignored: the app keeps running and the terminal is never torn down")
    func ignoredWithoutAShell() async throws {
        let pty = try pty()
        let pid = try #require(spawn(playgroundURL.path, environment: ["TERM=xterm-256color", "PATH=/usr/bin:/bin"], on: pty))
        defer { reap(pid) }
        let screen = Screen(master: pty.master)
        #expect(screen.wait(for: "SwiftCLIKit playground"))

        screen.forget()
        var ctrlZ: UInt8 = 0x1A
        #expect(write(pty.master, &ctrlZ, 1) == 1)
        screen.drain(waiting: 600)
        #expect(!screen.text.contains("\u{1B}[?1049l"))                  // never left the alternate screen
        #expect(processState(pid) != SSTOP)                              // never stopped

        // Still answering: a key changes the screen, and q ends it.
        var plus: UInt8 = UInt8(ascii: "+")
        screen.forget()
        #expect(write(pty.master, &plus, 1) == 1)
        screen.drain(waiting: 600)
        #expect(!screen.text.isEmpty)
        var quit: UInt8 = UInt8(ascii: "q")
        #expect(write(pty.master, &quit, 1) == 1)
        let status = try #require(await exitStatus(pid, screen: screen), "the process did not exit")
        #expect(status & 0x7F == 0)
    }

    @Test("under a real interactive shell: Ctrl-Z gives the shell a suspended job, fg redraws everything, q returns to the prompt")
    func suspendsUnderAShell() async throws {
        let pty = try pty()
        // `script` makes zsh the session leader of a terminal of its own, with job control, which is what a person's shell is:
        // the playground's process group then has a parent in the session, so a stop is real and something can resume it.
        let pid = try #require(spawn(
            "/usr/bin/script", arguments: ["-q", "/dev/null", "/bin/zsh", "-f", "-i"],
            environment: ["TERM=xterm-256color", "PATH=/usr/bin:/bin", "PS1=READY> ", "HOME=\(NSTemporaryDirectory())"], on: pty))
        defer { reap(pid) }
        let screen = Screen(master: pty.master)
        #expect(screen.wait(for: "READY> "))

        let master = FileHandle(fileDescriptor: pty.master, closeOnDealloc: false)
        func type(_ text: String) { master.write(Data(text.utf8)) }

        // 1. Run the playground under the shell.
        screen.forget()
        type(playgroundURL.path + "\n")
        #expect(screen.wait(for: "SwiftCLIKit playground"))
        #expect(screen.text.contains("\u{1B}[?1049h"))

        // 2. Ctrl-Z: the app puts the terminal back and the process stops; the shell reports a suspended job and prompts.
        screen.forget()
        var ctrlZ: UInt8 = 0x1A
        #expect(write(pty.master, &ctrlZ, 1) == 1)
        #expect(screen.wait(for: "suspended"), "the shell did not report a suspended job; the terminal showed \(screen.text.debugDescription.suffix(200))")
        #expect(screen.text.contains("\u{1B}[?1049l"))                   // alternate screen left before the stop
        #expect(screen.wait(for: "READY> "))

        // 3. fg: continued, it sets the terminal up again and draws from a clear screen.
        screen.forget()
        type("fg\n")
        #expect(screen.wait(for: "SwiftCLIKit playground"))
        #expect(screen.text.contains("\u{1B}[?1049h"))
        #expect(screen.text.contains("\u{1B}[2J"))

        // 4. It still answers keys, and q returns to the shell's prompt.
        screen.forget()
        type("q")
        #expect(screen.wait(for: "READY> "))
        type("exit\n")
    }
}

private extension Array where Element == String {
    /// Calls `body` with a null-terminated array of C strings for these.
    func withCStrings<R>(_ body: ([UnsafeMutablePointer<CChar>?]) -> R) -> R {
        let pointers = map { strdup($0) }
        defer { pointers.forEach { free($0) } }
        return body(pointers)
    }
}
#endif
