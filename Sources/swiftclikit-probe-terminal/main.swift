// main.swift
// swiftclikit-probe-terminal
//
// Run this in a terminal and paste what it prints into the table in
// project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md §10. It asks the terminal for its default colours (OSC 10
// and 11, then device attributes), and shows exactly which bytes came back and how long they took, so "does this terminal answer?" is
// a measured fact about that terminal rather than a claim about the protocol. It changes nothing, and puts the terminal back.
//

import Foundation
import SwiftCLIKit
import SwiftGUIKit
import DesignTokens
#if canImport(os)
import os
#endif

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)

/// Writes a line to standard output: this tool's output is its whole purpose, so it is written, not logged.
func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

/// A byte as two upper-case hex digits.
func hex2(_ byte: UInt8) -> String {
    let digits = String(byte, radix: 16, uppercase: true)
    return digits.count < 2 ? "0" + digits : digits
}

/// A number rounded to two decimal places.
func twoDecimals(_ value: Double) -> String {
    guard value.isFinite, abs(value) < 1_000_000 else { return "n/a" }
    let hundredths = Int((value * 100).rounded())
    let fraction = abs(hundredths % 100)
    return "\(hundredths / 100).\(fraction < 10 ? "0" : "")\(fraction)"
}

/// A byte as a person can read it: ESC as `ESC`, BEL as `BEL`, other control bytes in hex.
func readable(_ bytes: [UInt8]) -> String {
    bytes.map { byte -> String in
        switch byte {
        case 0x1B: return "ESC"
        case 0x07: return "BEL"
        case 0x20...0x7E: return String(UnicodeScalar(byte))
        default: return "\\x" + hex2(byte)
        }
    }.joined(separator: " ")
}

let environment = ProcessInfo.processInfo.environment
say("swiftclikit-probe-terminal")
say("TERM=\(environment["TERM"] ?? "-")  TERM_PROGRAM=\(environment["TERM_PROGRAM"] ?? "-")  COLORFGBG=\(environment["COLORFGBG"] ?? "-")")
say("inside tmux: \(environment["TMUX"] != nil ? "yes" : "no")   over SSH: \(environment["SSH_CONNECTION"] != nil ? "yes" : "no")")
say("SWIFTCLIKIT_BACKGROUND=\(environment[TerminalColors.backgroundOverrideKey] ?? "-")  SWIFTCLIKIT_FOREGROUND=\(environment[TerminalColors.foregroundOverrideKey] ?? "-")")

guard let channel = TTYQueryChannel() else {
    say("/dev/tty: not available. There is no terminal to ask, so the answer comes from the environment alone:")
    let colors = await TerminalColors.detect(environment: environment, channel: nil)
    say("resolved: dark=\(colors.isDark) confidence=\(colors.confidence) background=\(colors.background?.hex ?? "-")")
    exit(0)
}
say("/dev/tty: opened")

// The exchange itself, written out here so the raw bytes can be shown. The library's own `detect` is run afterwards for its verdict.
let questions: [UInt8] = [0x1B] + Array("]10;?".utf8) + [0x07] + [0x1B] + Array("]11;?".utf8) + [0x07] + [0x1B] + Array("[c".utf8)
let timeout = Duration.milliseconds(500)
let clock = ContinuousClock()
let start = clock.now
var received: [UInt8] = []
var sawDeviceAttributes = false
do {
    try channel.write(questions)
    let deadline = start.advanced(by: timeout)
    while !sawDeviceAttributes, clock.now < deadline {
        let chunk = try await channel.read(timeout: clock.now.duration(to: deadline))
        if chunk.isEmpty { break }
        received += chunk
        sawDeviceAttributes = received.contains(0x63) && received.contains(0x5B)   // a CSI reply ending in 'c'
    }
} catch {
    #if canImport(os)
    Logger(subsystem: "com.swiftclikit", category: "probe").error("The terminal could not be asked: \(error.localizedDescription, privacy: .public)")
    #endif
    say("the terminal could not be asked: \(error)")
}
let elapsed = start.duration(to: clock.now)
channel.close()

if received.isEmpty {
    say("OSC 10/11 + DA1: no bytes came back within \(timeout). This terminal did not answer.")
} else {
    say("bytes back (\(received.count), after \(elapsed)): \(readable(received))")
    let text = String(decoding: received, as: UTF8.self)
    let background = text.range(of: "\u{1B}]11;").map { OSCColorReply.parse(String(text[$0.lowerBound...])) } ?? nil
    let foreground = text.range(of: "\u{1B}]10;").map { OSCColorReply.parse(String(text[$0.lowerBound...])) } ?? nil
    say("background reply: \(background.map { $0.color.hex } ?? "none")   foreground reply: \(foreground.map { $0.color.hex } ?? "none")")
    say(sawDeviceAttributes ? "device attributes: answered (so a missing colour means the terminal ignores that OSC)" : "device attributes: not seen")
}

let colors = await TerminalColors.detect(environment: environment)
say("library verdict: dark=\(colors.isDark) confidence=\(colors.confidence) background=\(colors.background?.hex ?? "-") foreground=\(colors.foreground?.hex ?? "-")")

if let background = colors.background {
    let swiss = Theme.swiss.palette.accent.value(in: colors.isDark ? .dark : .light, increasedContrast: false).rgb
    let accent = TerminalRGB(r: swiss.red, g: swiss.green, b: swiss.blue)
    let before = ContrastFit.contrastRatio(accent, background)
    say("Swiss accent \(accent.hex) on this background: \(twoDecimals(before)):1")
    for target in [3.0, 4.5] {
        if let fitted = ContrastFit.fit(accent, against: background, target: target) {
            say("  fitted to \(target):1 -> \(fitted.hex) (\(twoDecimals(ContrastFit.contrastRatio(fitted, background))):1)")
        } else {
            say("  fitted to \(target):1 -> no colour of that hue reaches it; the resolver would use the terminal's own foreground, bold")
        }
    }
}

#else
say("swiftclikit-probe-terminal needs a POSIX terminal; this platform has none.")
#endif
