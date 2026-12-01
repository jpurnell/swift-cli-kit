// TerminalColors+Detect.swift
// SwiftCLIKit
//
// Phase 2 of terminal colour detection: ask the terminal, then resolve the answer with the environment.

import Foundation

extension TerminalColors {

    /// Finds the terminal's colours: asks the terminal (if there is a channel to ask it on) and resolves its answer with the
    /// environment by the rules of ``resolve(environment:queried:)``.
    ///
    /// **It never throws and never waits past `timeout`**: any failure yields the answer the environment alone gives. If
    /// `SWIFTCLIKIT_BACKGROUND` holds a usable value the terminal is not asked at all, since that value wins anyway.
    ///
    /// - Parameters:
    ///   - environment: Environment variables, typically `ProcessInfo.processInfo.environment`.
    ///   - channel: How to reach the terminal, or `nil` to use the environment alone.
    ///   - timeout: The longest to wait for the terminal.
    public static func detect(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        channel: (any TerminalQueryChannel)?,
        timeout: Duration = .milliseconds(150)
    ) async -> TerminalColors {
        let fromEnvironment = resolve(environment: environment, queried: nil)
        guard fromEnvironment.confidence != .explicit, let channel else { return fromEnvironment }
        let queried = await TerminalColorQuery.run(channel: channel, timeout: timeout)
        return resolve(environment: environment, queried: queried)
    }

    /// Finds the terminal's colours by asking the process's own terminal (`/dev/tty`), if it has one, as
    /// ``detect(environment:channel:timeout:)`` does for a channel you supply. Without a terminal, or on a platform with none, it is
    /// the environment-only answer.
    public static func detect(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeout: Duration = .milliseconds(150)
    ) async -> TerminalColors {
        let channel = defaultChannel()
        defer { (channel as? TerminalChannelClosing)?.closeChannel() }
        return await detect(environment: environment, channel: channel, timeout: timeout)
    }

    /// The process's terminal as a channel, where there is one.
    private static func defaultChannel() -> (any TerminalQueryChannel)? {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        return TTYQueryChannel()
        #else
        return nil
        #endif
    }
}

/// A channel `detect` opened itself and must close.
private protocol TerminalChannelClosing {
    func closeChannel()
}

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
extension TTYQueryChannel: TerminalChannelClosing {
    fileprivate func closeChannel() { close() }
}
#endif
