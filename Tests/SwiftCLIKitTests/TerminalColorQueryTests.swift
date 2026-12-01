// TerminalColorQueryTests.swift
// SwiftCLIKit
// Asking a terminal for its colours (RED first): the reply scanner, the OSC 10 / OSC 11 / device-attributes exchange against a
// scripted terminal, and `detect`, which never throws and never waits past its timeout.
// Design: project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md §3, §4, §10.

import Foundation
import Testing
@testable import SwiftCLIKit

private let esc: UInt8 = 0x1B
private let bel: UInt8 = 0x07

private func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
private func osc(_ code: Int, _ rgb: String, terminator: [UInt8] = [bel]) -> [UInt8] {
    [esc] + bytes("]\(code);rgb:\(rgb)") + terminator
}
private let st: [UInt8] = [esc, 0x5C]
private let da1: [UInt8] = [esc] + bytes("[?62;4c")
private let white = osc(11, "ffff/ffff/ffff")
private let blackText = osc(10, "0000/0000/0000")

// MARK: - The scanner

@Suite("TerminalReplyScanner")
struct TerminalReplyScannerTests {

    @Test("a background reply, a foreground reply and a device-attributes reply are told apart")
    func threeKinds() {
        var scanner = TerminalReplyScanner()
        let replies = scanner.feed(white + blackText + da1)
        #expect(replies == [
            .color(OSCColorReply(target: .background, color: TerminalRGB(r: 255, g: 255, b: 255))),
            .color(OSCColorReply(target: .foreground, color: TerminalRGB(r: 0, g: 0, b: 0))),
            .deviceAttributes,
        ])
    }

    @Test("a reply split anywhere across reads is still found, whole")
    func splitAnywhere() {
        let whole = white + da1
        for cut in 1..<whole.count {
            var scanner = TerminalReplyScanner()
            let first = scanner.feed(Array(whole[..<cut]))
            let second = scanner.feed(Array(whole[cut...]))
            #expect(first + second == [
                .color(OSCColorReply(target: .background, color: TerminalRGB(r: 255, g: 255, b: 255))),
                .deviceAttributes,
            ], "cut at \(cut)")
        }
    }

    @Test("both terminators are accepted: BEL and ESC backslash")
    func terminators() {
        var scanner = TerminalReplyScanner()
        let replies = scanner.feed(osc(11, "0000/0000/0000", terminator: st) + osc(10, "ffff/ffff/ffff", terminator: [bel]))
        #expect(replies.count == 2)
    }

    @Test("garbage before, between and after replies is skipped")
    func garbage() {
        var scanner = TerminalReplyScanner()
        let replies = scanner.feed(bytes("junk") + white + [0x00, 0xFF, 0x7F] + bytes("more") + da1 + bytes("tail"))
        #expect(replies.count == 2)
    }

    @Test("an OSC that is not a colour reply, and a CSI that is not device attributes, are ignored")
    func otherSequences() {
        var scanner = TerminalReplyScanner()
        let otherOSC = [esc] + bytes("]0;window title") + [bel]
        let cursorReport = [esc] + bytes("[12;40R")
        #expect(scanner.feed(otherOSC + cursorReport).isEmpty)
    }

    @Test("a malformed colour reply yields nothing, and does not hide a reply that follows it")
    func malformed() {
        var scanner = TerminalReplyScanner()
        let bad = [esc] + bytes("]11;rgb:zz/zz/zz") + [bel]
        #expect(scanner.feed(bad + white).count == 1)
    }

    @Test("an unterminated sequence is held for more bytes, and dropped if it grows absurdly long")
    func unterminated() {
        var scanner = TerminalReplyScanner()
        #expect(scanner.feed([esc] + bytes("]11;rgb:ffff/ffff")).isEmpty)
        #expect(scanner.feed(bytes("/ffff")).isEmpty)
        let final = scanner.feed([bel])
        #expect(final.count == 1)

        var flooded = TerminalReplyScanner()
        _ = flooded.feed([esc] + bytes("]11;") + [UInt8](repeating: 0x41, count: 5_000))
        // After the flood, a good reply is still found: the scanner did not wedge.
        #expect(flooded.feed(white).count == 1)
    }

    @Test("device attributes with different parameters are all recognised")
    func da1Variants() {
        for body in ["[?1;2c", "[?62;1;2;4;6;9;15;22c", "[?c", "[?6c"] {
            var scanner = TerminalReplyScanner()
            #expect(scanner.feed([esc] + bytes(body)) == [.deviceAttributes], "\(body)")
        }
    }
}

// MARK: - A scripted terminal

/// What one read of the scripted channel does.
private enum Step: Sendable {
    case bytes([UInt8])
    case timeout          // the deadline passes with nothing: an empty read
    case fail             // the terminal went away
}

private struct ChannelGone: Error {}

private final class ScriptedChannel: TerminalQueryChannel, Sendable {
    private let steps: LockedState<[Step]>
    let written = Recorder<[UInt8]>()
    let readTimeouts = Recorder<Duration>()
    private let failWrites: Bool

    init(_ steps: [Step], failWrites: Bool = false) {
        self.steps = LockedState(steps)
        self.failWrites = failWrites
    }

    func write(_ bytes: [UInt8]) throws {
        if failWrites { throw ChannelGone() }
        written.append(bytes)
    }

    func read(timeout: Duration) async throws -> [UInt8] {
        readTimeouts.append(timeout)
        let step = steps.withLock { $0.isEmpty ? Step.timeout : $0.removeFirst() }
        switch step {
        case .bytes(let b): return b
        case .timeout: return []
        case .fail: throw ChannelGone()
        }
    }
}

private let queries: [UInt8] = [esc] + bytes("]10;?") + [bel] + [esc] + bytes("]11;?") + [bel] + [esc] + bytes("[c")

// MARK: - The exchange

@Suite("TerminalColorQuery")
struct TerminalColorQueryTests {

    private func query(_ channel: ScriptedChannel, timeout: Duration = .milliseconds(150)) async -> TerminalColors.QueryResult? {
        await TerminalColorQuery.run(channel: channel, timeout: timeout)
    }

    @Test("it asks for the foreground, the background and then the device attributes, in one write")
    func asks() async {
        let channel = ScriptedChannel([.bytes(blackText + white + da1)])
        _ = await query(channel)
        #expect(channel.written.values == [queries])
    }

    @Test("both answers, then the device attributes: both colours")
    func bothAnswered() async {
        let channel = ScriptedChannel([.bytes(blackText + white + da1)])
        let result = await query(channel)
        #expect(result == .init(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: TerminalRGB(r: 0, g: 0, b: 0)))
    }

    @Test("the answers may come in the other order, and in pieces")
    func otherOrderAndPieces() async {
        let all = white + blackText + da1
        let channel = ScriptedChannel(all.map { Step.bytes([$0]) })   // one byte per read
        let result = await query(channel)
        #expect(result == .init(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: TerminalRGB(r: 0, g: 0, b: 0)))
    }

    @Test("only the background answered")
    func onlyBackground() async {
        let channel = ScriptedChannel([.bytes(white + da1)])
        let result = await query(channel)
        #expect(result == .init(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: nil))
    }

    @Test("a terminal that ignores OSC but answers device attributes returns at once with nothing, without waiting out the timeout")
    func ignoresOSC() async {
        let channel = ScriptedChannel([.bytes(da1)])
        let result = await query(channel, timeout: .seconds(30))
        #expect(result == nil)
        #expect(channel.readTimeouts.values.count == 1)   // one read, and the device-attributes reply ended it
    }

    @Test("a terminal that says nothing at all gives up at the timeout, with nothing")
    func silent() async {
        let channel = ScriptedChannel([.timeout])
        #expect(await query(channel) == nil)
    }

    @Test("an answer that arrives after the timeout is not waited for")
    func late() async {
        let channel = ScriptedChannel([.timeout, .bytes(white + da1)])
        #expect(await query(channel) == nil)
        #expect(channel.readTimeouts.values.count == 1)
    }

    @Test("garbage and then the device attributes: nothing, and no trap")
    func garbage() async {
        let channel = ScriptedChannel([.bytes([0x00, 0xFF, 0x41] + bytes("not a reply")), .bytes(da1)])
        #expect(await query(channel) == nil)
    }

    @Test("the terminal going away mid-query: whatever was learned is kept, and nothing is thrown")
    func goesAway() async {
        let channel = ScriptedChannel([.bytes(white), .fail])
        let result = await query(channel)
        #expect(result == .init(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: nil))
    }

    @Test("a channel that cannot be written to gives nothing, and no read is attempted")
    func writeFails() async {
        let channel = ScriptedChannel([.bytes(white + da1)], failWrites: true)
        #expect(await query(channel) == nil)
        #expect(channel.readTimeouts.values.isEmpty)
    }

    @Test("every read is offered only the time that is left, never more than the timeout")
    func remainingTime() async {
        let channel = ScriptedChannel([.bytes(white), .bytes(blackText), .bytes(da1)])
        _ = await query(channel, timeout: .seconds(10))
        #expect(!channel.readTimeouts.values.isEmpty)
        for t in channel.readTimeouts.values { #expect(t <= .seconds(10) && t > .zero) }
    }
}

// MARK: - detect

@Suite("TerminalColors.detect")
struct TerminalColorsDetectTests {

    @Test("with no channel it is the environment-only answer, and it does not throw")
    func noChannel() async {
        let colors = await TerminalColors.detect(environment: ["COLORFGBG": "0;15"], channel: nil)
        #expect(colors == TerminalColors.resolve(environment: ["COLORFGBG": "0;15"], queried: nil))
        #expect(colors.confidence == .hinted)
    }

    @Test("a terminal's answer becomes a queried result")
    func queried() async {
        let channel = ScriptedChannel([.bytes(blackText + white + da1)])
        let colors = await TerminalColors.detect(environment: [:], channel: channel)
        #expect(colors.confidence == .queried)
        #expect(colors.background == TerminalRGB(r: 255, g: 255, b: 255))
        #expect(colors.isDark == false)
    }

    @Test("a failing channel is the environment-only answer, not an error")
    func failing() async {
        let channel = ScriptedChannel([.fail])
        let colors = await TerminalColors.detect(environment: [:], channel: channel)
        #expect(colors == TerminalColors.resolve(environment: [:], queried: nil))
        #expect(colors.confidence == .assumed)
    }

    @Test("an explicit background override means the terminal is not asked")
    func overrideSkipsTheQuery() async {
        let channel = ScriptedChannel([.bytes(white + da1)])
        let colors = await TerminalColors.detect(environment: ["SWIFTCLIKIT_BACKGROUND": "#101010"], channel: channel)
        #expect(channel.written.values.isEmpty)
        #expect(colors.confidence == .explicit)
        #expect(colors.background == TerminalRGB(r: 0x10, g: 0x10, b: 0x10))
    }

    @Test("an override that is not usable does not stop the terminal being asked")
    func badOverrideIsIgnored() async {
        let channel = ScriptedChannel([.bytes(white + da1)])
        let colors = await TerminalColors.detect(environment: ["SWIFTCLIKIT_BACKGROUND": "purple"], channel: channel)
        #expect(!channel.written.values.isEmpty)
        #expect(colors.confidence == .queried)
    }

    @Test("it returns within the timeout when the terminal never answers", .timeLimit(.minutes(1)))
    func boundedByTheTimeout() async {
        let channel = ScriptedChannel([])   // every read is an empty timeout
        let colors = await TerminalColors.detect(environment: [:], channel: channel, timeout: .milliseconds(50))
        #expect(colors.confidence == .assumed)
    }
}
