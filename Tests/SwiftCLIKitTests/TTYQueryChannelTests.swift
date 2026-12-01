// TTYQueryChannelTests.swift
// SwiftCLIKit
// The real terminal channel, against a scripted pseudo-terminal (RED first): answers both, ignores OSC, answers late, sends garbage,
// closes mid-query; and after every case the terminal settings are what they were. Design: 2026-11-26_TerminalColorDetection_Phases2to5.md §6, §10.

#if canImport(Darwin)
import Foundation
import Testing
@testable import SwiftCLIKit

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

private let esc: UInt8 = 0x1B
private let bel: UInt8 = 0x07
private func osc(_ code: Int, _ rgb: String) -> [UInt8] { [esc] + Array("]\(code);rgb:\(rgb)".utf8) + [bel] }
private let white = osc(11, "ffff/ffff/ffff")
private let blackText = osc(10, "0000/0000/0000")
private let da1: [UInt8] = [esc] + Array("[?62;4c".utf8)

@Suite("TTYQueryChannel", .serialized)
struct TTYQueryChannelTests {

    /// Plays the terminal: waits for the app's questions, then does `reply`.
    private func playTerminal(_ pty: PTYPair, reply: @escaping @Sendable (PTYPair) async -> Void) -> Task<Void, Never> {
        Task {
            _ = await pty.readFromApp(atLeast: TerminalColorQuery.questions.count)
            await reply(pty)
        }
    }

    @Test("a terminal that answers both questions: both colours, queried")
    func answersBoth() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let terminal = playTerminal(pty) { $0.answer(blackText + white + da1) }
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .seconds(3))
        await terminal.value
        #expect(colors.confidence == .queried)
        #expect(colors.background == TerminalRGB(r: 255, g: 255, b: 255))
        #expect(colors.foreground == TerminalRGB(r: 0, g: 0, b: 0))
        channel.close()
    }

    @Test("the questions arrive at the terminal exactly as written")
    func questionsArrive() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        try channel.write(TerminalColorQuery.questions)
        let seen = await pty.readFromApp(atLeast: TerminalColorQuery.questions.count)
        #expect(seen == TerminalColorQuery.questions)
        channel.close()
    }

    @Test("a terminal that ignores OSC but answers device attributes returns well before the timeout", .timeLimit(.minutes(1)))
    func ignoresOSC() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let terminal = playTerminal(pty) { $0.answer(da1) }
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .seconds(3600))
        await terminal.value
        #expect(colors.confidence == .assumed)
        channel.close()
    }

    @Test("an answer that comes after the timeout is not waited for")
    func late() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let terminal = playTerminal(pty) { pty in
            try? await Task.sleep(for: .milliseconds(600))   // silent: a scripted terminal's delay
            pty.answer(white + da1)
        }
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .milliseconds(100))
        #expect(colors.confidence == .assumed)
        channel.close()
        await terminal.value
    }

    @Test("garbage and then device attributes: nothing learned, no trap")
    func garbage() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let terminal = playTerminal(pty) { $0.answer([0x00, 0xFF, 0x41, 0x42] + Array("not a reply".utf8) + da1) }
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .seconds(3))
        await terminal.value
        #expect(colors.confidence == .assumed)
        channel.close()
    }

    @Test("the terminal closing mid-query: what it said before is kept, and nothing hangs")
    func closesMidQuery() async throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let terminal = playTerminal(pty) { pty in
            pty.answer(white)
            try? await Task.sleep(for: .milliseconds(50))   // silent: a scripted terminal's delay
            pty.closeMaster()
        }
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .seconds(3600))
        await terminal.value
        #expect(colors.confidence == .queried)
        #expect(colors.background == TerminalRGB(r: 255, g: 255, b: 255))
        channel.close()
    }

    @Test("while the channel is open the terminal is not echoing or line-buffering; after close() it is as it was")
    func settingsRestored() async throws {
        let pty = try #require(PTYPair())
        let before = try #require(pty.slaveSettings())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        let during = try #require(pty.slaveSettings())
        #expect(during.c_lflag & tcflag_t(ICANON) == 0)
        #expect(during.c_lflag & tcflag_t(ECHO) == 0)
        channel.close()
        let after = try #require(pty.slaveSettings())
        #expect(sameSettings(before, after))
    }

    @Test("the settings are restored after every outcome, and by simply letting the channel go")
    func restoredAfterEveryOutcome() async throws {
        let scripts: [@Sendable (PTYPair) async -> Void] = [
            { $0.answer(blackText + white + da1) },
            { $0.answer(da1) },
            { $0.answer([0x00, 0xFF] + da1) },
            { _ in },
        ]
        for script in scripts {
            let pty = try #require(PTYPair())
            let before = try #require(pty.slaveSettings())
            do {
                let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
                let terminal = playTerminal(pty, reply: script)
                _ = await TerminalColors.detect(environment: [:], channel: channel, timeout: .milliseconds(200))
                await terminal.value
            }   // the channel is released here: deinit must restore
            let after = try #require(pty.slaveSettings())
            #expect(sameSettings(before, after))
        }
    }

    @Test("closing twice is harmless, and a closed channel refuses to write")
    func closeTwice() throws {
        let pty = try #require(PTYPair())
        let channel = try #require(TTYQueryChannel(fileDescriptor: pty.slave))
        channel.close()
        channel.close()
        #expect(throws: (any Error).self) { try channel.write([0x41]) }
    }

    @Test("something that is not a terminal is not a channel")
    func notATerminal() throws {
        var fds: [Int32] = [0, 0]
        #expect(pipe(&fds) == 0)
        defer { close(fds[0]); close(fds[1]) }
        #expect(TTYQueryChannel(fileDescriptor: fds[0]) == nil)
    }
}
#endif
