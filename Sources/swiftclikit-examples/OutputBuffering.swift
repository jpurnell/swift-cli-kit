// LOGGING-EXEMPT: example/demo program
// OutputBuffering.swift
// swiftclikit-examples

import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Makes `print` output reach the terminal as it is written, so animation frames appear smoothly.
///
/// On Darwin this turns stdio buffering off. On Linux it does nothing: Glibc declares `stdout` as a
/// mutable global, which Swift 6 strict concurrency refuses to let you name, so there is no way to
/// call `setvbuf` on it from here. Frames there are pushed out by ``flushStdout()`` instead, and
/// output that never calls it may appear in chunks. (`RealBackend.write` has no such limit.)
func disableStdoutBuffering() {
    #if canImport(Darwin)
    setvbuf(stdout, nil, _IONBF, 0)
    #endif
}

/// Flushes every open output stream. `fflush(nil)` rather than `fflush(stdout)`, for the reason above.
func flushStdout() {
    fflush(nil)
}
