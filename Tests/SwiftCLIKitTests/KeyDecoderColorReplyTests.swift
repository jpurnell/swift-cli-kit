// KeyDecoderColorReplyTests.swift
// SwiftCLIKit
// A terminal's colour reply arrives on the keyboard's input. While a reader is told to expect one, the decoder takes it out of the
// key stream instead of reporting its bytes as keystrokes (RED first). Opt-in, because ESC ] is also how some terminals send Alt-].
// Design: project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md §4 "The decoder problem".

import Foundation
import Testing
@testable import SwiftCLIKit

private let esc: UInt8 = 0x1B
private let bel: UInt8 = 0x07
private func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
private let whiteReply = [esc] + bytes("]11;rgb:ffff/ffff/ffff") + [bel]
private let darkTextReply = [esc] + bytes("]10;rgb:1111/2222/3333") + [esc, 0x5C]

/// Everything a decoder produced from `input`: its keys, and the colour replies it set aside.
private func decode(_ input: [UInt8], recognizes: Bool = true, splitEvery: Int? = nil) -> (keys: [Key], replies: [OSCColorReply]) {
    var decoder = KeyDecoder(recognizesColorReplies: recognizes)
    var keys: [Key] = []
    var replies: [OSCColorReply] = []
    for byte in input {
        if let key = decoder.feed(byte) { keys.append(key) }
        replies.append(contentsOf: decoder.takeColorReplies())
    }
    if let last = decoder.finish() { keys.append(last) }
    replies.append(contentsOf: decoder.takeColorReplies())
    return (keys, replies)
}

@Suite("KeyDecoder: colour replies")
struct KeyDecoderColorReplyTests {

    @Test("a background reply is taken out of the key stream, and returned as a reply")
    func background() {
        let (keys, replies) = decode(whiteReply)
        #expect(keys.isEmpty)
        #expect(replies == [OSCColorReply(target: .background, color: TerminalRGB(r: 255, g: 255, b: 255))])
    }

    @Test("a foreground reply ended by ESC backslash")
    func foregroundWithST() {
        let (keys, replies) = decode(darkTextReply)
        #expect(keys.isEmpty)
        #expect(replies == [OSCColorReply(target: .foreground, color: TerminalRGB(r: 0x11, g: 0x22, b: 0x33))])
    }

    @Test("keys before and after a reply are untouched, and in order")
    func keysAround() {
        let (keys, replies) = decode(bytes("a") + whiteReply + bytes("b"))
        #expect(keys == [.character("a"), .character("b")])
        #expect(replies.count == 1)
    }

    @Test("two replies back to back")
    func two() {
        let (keys, replies) = decode(darkTextReply + whiteReply)
        #expect(keys.isEmpty)
        #expect(replies.count == 2)
    }

    @Test("a reply is the same however the bytes are delivered: one at a time, or all together")
    func chunkingDoesNotMatter() {
        let all = bytes("x") + whiteReply + bytes("y")
        // `decode` already feeds one byte at a time; the decoder holds no state between bytes except its own.
        let (keys, replies) = decode(all)
        #expect(keys == [.character("x"), .character("y")])
        #expect(replies.count == 1)
    }

    @Test("without the opt-in, ESC ] is a bare escape and the rest are ordinary characters, as it always was")
    func offByDefault() {
        let (keys, replies) = decode(whiteReply, recognizes: false)
        #expect(keys.first == .escape)
        #expect(keys.count > 2)
        #expect(replies.isEmpty)
        var plain = KeyDecoder()
        #expect(plain.feed(esc) == nil)
        #expect(plain.feed(0x5D) == .escape)   // the default decoder is the old one
    }

    @Test("an OSC that is not a colour reply (a title, say) is not recognised: a bare escape and ordinary characters, as without the opt-in")
    func otherOSC() {
        let (keys, replies) = decode([esc] + bytes("]0;my window") + [bel] + bytes("z"))
        #expect(replies.isEmpty)
        #expect(keys.first == .escape)
    }

    @Test("a colour reply with a malformed colour is swallowed, gives no reply, and does not disturb the keys after it")
    func malformed() {
        let (keys, replies) = decode([esc] + bytes("]11;rgb:zz/zz/zz") + [bel] + bytes("k"))
        #expect(replies.isEmpty)
        #expect(keys == [.character("k")])
    }

    @Test("a reply that never ends is discarded through its terminator without growing, and keys after it come through")
    func overlong() {
        let flood = [esc] + bytes("]11;") + [UInt8](repeating: 0x41, count: 5_000)
        let (keys, replies) = decode(flood + [bel] + bytes("k"))
        #expect(replies.isEmpty)
        #expect(keys == [.character("k")])
    }

    @Test("a new escape sequence starting inside an unfinished reply abandons it and is decoded as itself")
    func abandoned() {
        let (keys, replies) = decode([esc] + bytes("]11;rgb:ff") + [esc] + bytes("[A"))
        #expect(replies.isEmpty)
        #expect(keys == [.arrowUp])
    }

    @Test("ESC ] followed by something that cannot start a colour reply is a bare escape, even with the opt-in")
    func notAColourReply() {
        let (keys, replies) = decode([esc, 0x5D, 0x78])   // ESC ] x
        #expect(replies.isEmpty)
        #expect(keys.first == .escape)
    }

    @Test("inside a reply the decoder is neither between keys nor waiting on a lone escape")
    func stateFlags() {
        var decoder = KeyDecoder(recognizesColorReplies: true)
        for byte in [esc] + bytes("]11;rgb:ff") { _ = decoder.feed(byte) }
        #expect(decoder.isBetweenKeys == false)
        #expect(decoder.isAfterLoneEscape == false)
        #expect(decoder.finish() == nil)
    }
}

@Suite("KeyReader: colour replies")
struct KeyReaderColorReplyTests {

    private func reader(_ input: [UInt8], recognizes: Bool = true) -> KeyReader {
        let pipe = Pipe()
        pipe.fileHandleForWriting.write(Data(input))
        pipe.fileHandleForWriting.closeFile()
        return KeyReader(terminal: RawTerminal(fileDescriptor: pipe.fileHandleForReading.fileDescriptor), recognizesColorReplies: recognizes)
    }

    @Test("a reply between keys is not a key, and is delivered to whoever is listening")
    func relays() async {
        let reader = reader(bytes("a") + whiteReply + bytes("b"))
        var heard: [OSCColorReply] = []
        let listening = Task { () -> [OSCColorReply] in
            var found: [OSCColorReply] = []
            for await reply in reader.colorReplies { found.append(reply); break }
            return found
        }
        #expect(reader.readKey() == .character("a"))
        #expect(reader.readKey() == .character("b"))   // the reply between them did not become a key
        heard = await listening.value
        #expect(heard == [OSCColorReply(target: .background, color: TerminalRGB(r: 255, g: 255, b: 255))])
    }

    @Test("without the opt-in nothing is held back, and no replies are produced")
    func optIn() {
        let reader = reader(whiteReply, recognizes: false)
        #expect(reader.readKey() == .escape)
    }
}
