// RawTerminalSuspendTests.swift
// SwiftCLIKit: leaving and re-entering raw mode, on a real (pseudo) terminal (RED first). What a Ctrl-Z needs: the shell must find the
// terminal in the state it expects, and the app must find it raw again.

#if canImport(Darwin)
import Foundation
import Testing
import Darwin
@testable import SwiftCLIKit

@Suite("RawTerminal: leaving and re-entering raw mode")
struct RawTerminalSuspendTests {

    private func lflag(_ descriptor: Int32) -> tcflag_t? {
        var attributes = termios()
        guard tcgetattr(descriptor, &attributes) == 0 else { return nil }
        return attributes.c_lflag
    }

    @Test("raw on creation; leaving puts back line mode and echo; entering again makes it raw")
    func roundTrip() throws {
        let pty = try #require(PTYPair())
        let before = try #require(lflag(pty.slave))
        #expect(before & tcflag_t(ICANON) == tcflag_t(ICANON))               // a fresh terminal is in line mode
        let terminal = RawTerminal(fileDescriptor: pty.slave)
        #expect(terminal.isRawMode)
        let raw = try #require(lflag(pty.slave))
        #expect(raw & tcflag_t(ICANON) == 0)
        #expect(raw & tcflag_t(ECHO) == 0)

        terminal.leaveRawMode()
        let restored = try #require(lflag(pty.slave))
        #expect(restored & tcflag_t(ICANON) == tcflag_t(ICANON))
        #expect(restored & tcflag_t(ECHO) == tcflag_t(ECHO))
        #expect(!terminal.isRawMode)

        #expect(terminal.enterRawMode())
        let again = try #require(lflag(pty.slave))
        #expect(again & tcflag_t(ICANON) == 0)
        #expect(terminal.isRawMode)
    }

    @Test("both are harmless when repeated")
    func idempotent() throws {
        let pty = try #require(PTYPair())
        let terminal = RawTerminal(fileDescriptor: pty.slave)
        #expect(terminal.enterRawMode())                      // already raw
        terminal.leaveRawMode()
        terminal.leaveRawMode()                               // already left
        #expect(!terminal.isRawMode)
        #expect(terminal.enterRawMode())
        #expect(terminal.isRawMode)
    }

    @Test("a descriptor that is not a terminal has nothing to change, and entering it is not a failure")
    func notATerminal() throws {
        var pipeEnds: [Int32] = [0, 0]
        #expect(pipe(&pipeEnds) == 0)
        defer { close(pipeEnds[0]); close(pipeEnds[1]) }
        let terminal = RawTerminal(fileDescriptor: pipeEnds[0])
        #expect(!terminal.isRawMode)
        terminal.leaveRawMode()
        #expect(terminal.enterRawMode())
    }
}
#endif
