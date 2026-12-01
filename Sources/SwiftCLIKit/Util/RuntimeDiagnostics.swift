// RuntimeDiagnostics.swift
// SwiftCLIKit
//
// Where the App runtime and terminal colour detection say what they could not do. Fixed text only: a message never carries a value
// that was being handled, so nothing a person typed or a terminal sent can reach a log line. Writes to the unified log where there
// is one and is silent elsewhere.

#if canImport(os)
import os
#endif

/// The runtime's logger.
enum RuntimeDiagnostics {
    static let logger = RuntimeLogger()
}

/// A logger that takes fixed text only, so no value can be interpolated into a log line.
struct RuntimeLogger: Sendable {
    /// Records something expected, such as a wait ended by cancellation. Debug level: not kept unless asked for.
    func debug(_ message: StaticString) {
        #if canImport(os)
        Logger(subsystem: "com.swiftclikit", category: "Runtime").debug("\(message, privacy: .public)")
        #endif
    }

    /// Records a step that failed and was turned into a fallback.
    func error(_ message: StaticString) {
        #if canImport(os)
        Logger(subsystem: "com.swiftclikit", category: "Runtime").error("\(message, privacy: .public)")
        #endif
    }
}
