// TerminalColorQuery.swift
// SwiftCLIKit
//
// The exchange that asks a terminal for its colours: OSC 10 (foreground), OSC 11 (background), then primary device attributes. Every
// terminal answers the last one, and it answers after the others, so its reply says "that is everything I will tell you": a terminal
// that ignores the colour questions is not waited on for the whole timeout.

import Foundation

/// Asks a terminal for its default foreground and background colours.
enum TerminalColorQuery {

    /// OSC 10 `?`, OSC 11 `?` (each ended by BEL) and CSI `c`, written together.
    static let questions: [UInt8] = {
        let esc: UInt8 = 0x1B
        let bel: UInt8 = 0x07
        return [esc] + Array("]10;?".utf8) + [bel] + [esc] + Array("]11;?".utf8) + [bel] + [esc] + Array("[c".utf8)
    }()

    /// Asks `channel` and reads its answers for at most `timeout`.
    ///
    /// Never throws and never waits past `timeout`: a channel that cannot be written to, that goes away, or that does not answer in
    /// time yields whatever was learned before that, or `nil` if nothing was.
    ///
    /// - Returns: The colours the terminal reported, or `nil` if it reported none.
    static func run(channel: any TerminalQueryChannel, timeout: Duration) async -> TerminalColors.QueryResult? {
        do {
            try channel.write(questions)
        } catch {
            RuntimeDiagnostics.logger.error("The terminal could not be written to; its colours come from the environment.")
            return nil
        }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var scanner = TerminalReplyScanner()
        var background: TerminalRGB?
        var foreground: TerminalRGB?
        var finished = false

        while !finished {
            let remaining = clock.now.duration(to: deadline)
            guard remaining > .zero else { break }
            let chunk: [UInt8]
            do {
                chunk = try await channel.read(timeout: remaining)
            } catch {
                RuntimeDiagnostics.logger.error("The terminal went away while it was being asked for its colours; keeping what it said.")
                break   // keep what was learned
            }
            if chunk.isEmpty { break }   // the time ran out with nothing
            for reply in scanner.feed(chunk) {
                switch reply {
                case .color(let color):
                    switch color.target {
                    case .background: background = color.color
                    case .foreground: foreground = color.color
                    }
                case .deviceAttributes:
                    finished = true
                }
            }
        }

        guard background != nil || foreground != nil else { return nil }
        return TerminalColors.QueryResult(background: background, foreground: foreground)
    }
}
