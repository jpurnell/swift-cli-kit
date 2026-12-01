// TerminalQueryChannel.swift
// SwiftCLIKit
//
// The seam between "ask the terminal a question" and "how bytes get to and from it". A real terminal is `TTYQueryChannel`; tests
// script one. Design: project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md §3, §8.

import Foundation

/// A way to write a question to a terminal and read its answer back, with a deadline on the reading.
public protocol TerminalQueryChannel: Sendable {
    /// Writes `bytes` to the terminal.
    /// - Throws: If the terminal cannot be written to.
    func write(_ bytes: [UInt8]) throws

    /// Reads whatever the terminal sends, waiting at most `timeout` for the first byte.
    ///
    /// - Returns: The bytes that arrived (at least one), or an empty array if `timeout` passed with nothing.
    /// - Throws: If the terminal has gone away.
    func read(timeout: Duration) async throws -> [UInt8]
}
