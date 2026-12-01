// TerminalReplyScanner.swift
// SwiftCLIKit
//
// Finds a terminal's replies in a stream of bytes that arrives in arbitrary pieces and may have anything else mixed in. It does no
// I/O: bytes go in, replies come out.

import Foundation

/// Picks colour replies (OSC 10 and 11) and device-attributes replies (CSI ? ... c) out of a byte stream.
///
/// Bytes may arrive split anywhere, and noise before, between and after replies is skipped. An unfinished sequence is held until the
/// rest arrives, and dropped if it grows longer than any real reply could be, so a flood cannot wedge the scanner.
struct TerminalReplyScanner: Sendable {

    /// A reply found in the stream.
    enum Reply: Sendable, Equatable {
        /// A reply to an OSC 10 or OSC 11 query.
        case color(OSCColorReply)
        /// A reply to a primary device-attributes query: the terminal has answered everything it will answer.
        case deviceAttributes
    }

    private var buffer: [UInt8] = []

    /// The longest an unfinished sequence may be before it is given up on.
    private static let longestPending = 512
    private static let esc: UInt8 = 0x1B
    private static let bel: UInt8 = 0x07
    private static let backslash: UInt8 = 0x5C
    private static let rightBracket: UInt8 = 0x5D
    private static let leftBracket: UInt8 = 0x5B
    private static let question: UInt8 = 0x3F
    private static let lowerC: UInt8 = 0x63

    /// Adds `bytes` and returns every reply they complete, in order.
    mutating func feed(_ bytes: [UInt8]) -> [Reply] {
        buffer.append(contentsOf: bytes)
        var replies: [Reply] = []
        var index = 0
        var waiting = false

        while index < buffer.count, !waiting {
            guard buffer[index] == Self.esc else {
                index += 1
                continue
            }
            guard index + 1 < buffer.count else {
                waiting = true   // a lone ESC at the end: the rest may be on its way
                continue
            }
            switch buffer[index + 1] {
            case Self.rightBracket:
                switch endOfOSC(from: index) {
                case .terminated(let after, let abandoned):
                    if !abandoned,
                       let reply = OSCColorReply.parse(String(decoding: buffer[index..<after], as: UTF8.self)) {
                        replies.append(.color(reply))
                    }
                    index = after
                case .incomplete:
                    if buffer.count - index > Self.longestPending { index += 2 } else { waiting = true }
                }
            case Self.leftBracket:
                switch endOfCSI(from: index) {
                case .terminated(let after, _):
                    if buffer[after - 1] == Self.lowerC, index + 2 < after, buffer[index + 2] == Self.question {
                        replies.append(.deviceAttributes)
                    }
                    index = after
                case .incomplete:
                    if buffer.count - index > Self.longestPending { index += 2 } else { waiting = true }
                }
            default:
                index += 1
            }
        }

        buffer = index < buffer.count ? Array(buffer[index...]) : []
        return replies
    }

    private enum End {
        /// The sequence ends before `after`. `abandoned` is true if a new ESC started before it was finished.
        case terminated(after: Int, abandoned: Bool)
        case incomplete
    }

    /// Where an OSC sequence starting at `start` (ESC ]) ends: at BEL or at ESC backslash.
    private func endOfOSC(from start: Int) -> End {
        var index = start + 2
        while index < buffer.count {
            let byte = buffer[index]
            if byte == Self.bel { return .terminated(after: index + 1, abandoned: false) }
            if byte == Self.esc {
                guard index + 1 < buffer.count else { return .incomplete }
                if buffer[index + 1] == Self.backslash { return .terminated(after: index + 2, abandoned: false) }
                return .terminated(after: index, abandoned: true)   // a new sequence began: this one was cut off
            }
            index += 1
        }
        return .incomplete
    }

    /// Where a CSI sequence starting at `start` (ESC [) ends: at its final byte, 0x40 to 0x7E.
    private func endOfCSI(from start: Int) -> End {
        var index = start + 2
        while index < buffer.count {
            let byte = buffer[index]
            if (0x40...0x7E).contains(byte) { return .terminated(after: index + 1, abandoned: false) }
            if byte == Self.esc { return .terminated(after: index, abandoned: true) }
            index += 1
        }
        return .incomplete
    }
}
