// SSHListenerCloseTests.swift
// SwiftCLIKitSSH

import Testing
import NIOCore
import SwiftCLIKit
@testable import SwiftCLIKitSSH

/// What `SSHListener.close()` does to the listening socket, observed on the listener's own channel.
///
/// This used to be checked by connecting to the closed port and expecting a refusal. That probe
/// failed once in CI (3.0.2, run 47870588520): every SSH test binds port 0, so once this
/// listener freed its ephemeral port another test's server could be handed the same number and
/// accept the probe. Asking the channel cannot be answered by anyone else's socket.
@Suite("SSHListener close")
struct SSHListenerCloseTests {

    @Test("close() closes the listening socket, so it stops accepting")
    func closeStopsAccepting() async throws {
        let server = SSHServer(port: 0, configuration: SSHConfiguration(authMode: .publicKey))
        let listener = try await server.listen { _, _ in }
        let channel = await listener.channel
        #expect(channel.isActive)

        try await listener.close()

        #expect(!channel.isActive)
    }
}
