// HostKeyTestSupport.swift
// SwiftCLIKitSSH
//
// What the host key suites share: the fixtures, a client that records the key a server
// presents, and a model of an OpenSSH key file the negative tests alter one field at a time.

import Testing
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import SwiftCLIKit
@testable import SwiftCLIKitSSH

/// Captures the host key a server presents, then abandons the handshake.
///
/// Completes `presented` exactly once: with the key, or with `nil` if `finish` is called first
/// (the timeout). The lock makes "first one wins" hold whichever thread gets there.
///
/// swift-nio-ssh calls `validateHostKey` only after it has verified the server's signature over
/// the exchange hash with that key, so a recorded key is one the server proved it holds.
final class HostKeyRecorder: NIOSSHClientServerAuthenticationDelegate, Sendable {
    private struct Abandon: Error {}

    let presented: EventLoopPromise<NIOSSHPublicKey?>
    private let done = LockedState(false)

    init(promise: EventLoopPromise<NIOSSHPublicKey?>) {
        self.presented = promise
    }

    func finish(_ key: NIOSSHPublicKey?) {
        let first = done.withLock { finished -> Bool in
            guard !finished else { return false }
            finished = true
            return true
        }
        if first { presented.succeed(key) }
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        finish(hostKey)
        validationCompletePromise.fail(Abandon())
    }
}

/// Never offers a credential: the handshake is abandoned at host key validation, before this
/// is asked.
final class NoUserAuth: NIOSSHClientUserAuthenticationDelegate, Sendable {
    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        nextChallengePromise.succeed(nil)
    }
}

/// The `ssh-keygen` fixtures, and files derived from them.
enum HostKeyFixtures {
    static let beginMarker = "-----BEGIN OPENSSH PRIVATE KEY-----"
    static let endMarker = "-----END OPENSSH PRIVATE KEY-----"

    /// Where a fixture is in the test bundle.
    static func url(_ name: String) throws -> URL {
        try #require(
            Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
            "fixture \(name) is missing from the test bundle"
        )
    }

    /// Copies a fixture to a fresh temporary file with the given mode, and returns its path.
    ///
    /// Git does not keep file modes, so the checked-in fixture cannot carry `0600` itself.
    static func copy(_ name: String, mode: Int = 0o600) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SSHHostKeyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: try url(name), to: destination)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: destination.path)
        return destination.path
    }

    /// A fixture's public half, read from the `.pub` file `ssh-keygen` wrote for it.
    static func publicKey(_ name: String) throws -> NIOSSHPublicKey {
        let line = try String(contentsOf: try url(name), encoding: .utf8)
        return try NIOSSHPublicKey(openSSHPublicKey: line.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Writes `contents` to a fresh temporary file with mode `0600`.
    static func temporaryFile(_ contents: String) throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SSHHostKeyTests-\(UUID().uuidString)")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url.path
    }

    /// The bytes inside a key file's armor.
    static func decoded(_ name: String) throws -> [UInt8] {
        let armored = try String(contentsOf: try url(name), encoding: .utf8)
        let body = armored.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined()
        return Array(try #require(Data(base64Encoded: body)))
    }

    /// Armors `bytes` as OpenSSH does: base64 in lines, between the two markers.
    static func armored(_ bytes: [UInt8]) -> String {
        beginMarker + "\n"
            + Data(bytes).base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n" + endMarker + "\n"
    }

    /// Connects to a server bound by `bindListener` and returns the host key it presents.
    static func presentedHostKey(by server: SSHServer) async throws -> NIOSSHPublicKey? {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let listener = try await server.bindListener(group: group) { _, _ in }
        let port = try #require(listener.localAddress?.port)

        let recorder = HostKeyRecorder(promise: group.next().makePromise(of: NIOSSHPublicKey?.self))
        let timeout = group.next().scheduleTask(in: .seconds(10)) { recorder.finish(nil) }

        let client = try await ClientBootstrap(group: group)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(
                        NIOSSHHandler(
                            role: .client(.init(userAuthDelegate: NoUserAuth(), serverAuthDelegate: recorder)),
                            allocator: channel.allocator,
                            inboundChildChannelInitializer: nil
                        )
                    )
                }
            }
            .connect(host: "127.0.0.1", port: port)
            .get()

        let key = try await recorder.presented.futureResult.get()
        timeout.cancel()
        try? await client.close()
        try await listener.close()
        try await group.shutdownGracefully()
        return key
    }
}

/// An unencrypted, single-key ECDSA file in OpenSSH's format, taken apart into its fields.
///
/// The negative tests start from a file `ssh-keygen` wrote, change one field, and write it
/// back, so each refusal is traced to the one thing that was altered. The reader here is the
/// tests' own and shares nothing with the loader.
struct ECDSAKeyFile {
    var publicType: [UInt8]
    var publicCurve: [UInt8]
    var publicPoint: [UInt8]
    var checkOne: [UInt8]
    var checkTwo: [UInt8]
    var privateType: [UInt8]
    var privateCurve: [UInt8]
    var privatePoint: [UInt8]
    /// The private scalar exactly as the file encodes it: an SSH mpint's bytes.
    var scalar: [UInt8]
    var comment: [UInt8]
    var padding: [UInt8]

    private static let magic = Array("openssh-key-v1\u{0}".utf8)

    /// Takes apart the named fixture.
    init(fixture name: String) throws {
        var outer = Cursor(bytes: try HostKeyFixtures.decoded(name))
        let magic = try outer.take(Self.magic.count)
        let cipher = try outer.string()
        let kdf = try outer.string()
        let kdfOptions = try outer.string()
        let keyCount = try outer.take(4)
        let none = Array("none".utf8)
        try #require(magic == Self.magic && cipher == none && kdf == none, "not an unencrypted OpenSSH key")
        try #require(kdfOptions.isEmpty && keyCount == [0, 0, 0, 1], "not a single unencrypted key")

        var publicBlob = Cursor(bytes: try outer.string())
        publicType = try publicBlob.string()
        publicCurve = try publicBlob.string()
        publicPoint = try publicBlob.string()
        try #require(publicBlob.isAtEnd)

        var section = Cursor(bytes: try outer.string())
        try #require(outer.isAtEnd)
        checkOne = try section.take(4)
        checkTwo = try section.take(4)
        privateType = try section.string()
        privateCurve = try section.string()
        privatePoint = try section.string()
        scalar = try section.string()
        comment = try section.string()
        padding = section.rest()
    }

    /// The file's bytes, before armor.
    func encoded() -> [UInt8] {
        let publicBlob = Self.string(publicType) + Self.string(publicCurve) + Self.string(publicPoint)
        let section = checkOne + checkTwo
            + Self.string(privateType) + Self.string(privateCurve) + Self.string(privatePoint)
            + Self.string(scalar) + Self.string(comment) + padding
        let none = Self.string(Array("none".utf8))
        return Self.magic + none + none + Self.string([]) + [0, 0, 0, 1]
            + Self.string(publicBlob) + Self.string(section)
    }

    /// Writes the file, armored, to a temporary path with mode `0600`.
    func write() throws -> String {
        try HostKeyFixtures.temporaryFile(HostKeyFixtures.armored(encoded()))
    }

    /// The padding OpenSSH would write after these fields: 1, 2, 3, … up to a multiple of 8.
    ///
    /// A test that changes a field's length calls this so the file stays one OpenSSH could
    /// have written in every respect but the one under test.
    mutating func repad() {
        padding = []
        let unpadded = encodedSectionLength()
        let needed = (8 - unpadded % 8) % 8
        padding = (0..<needed).map { UInt8($0 + 1) }
    }

    private func encodedSectionLength() -> Int {
        8 + [privateType, privateCurve, privatePoint, scalar, comment].reduce(0) { $0 + 4 + $1.count }
            + padding.count
    }

    private static func string(_ bytes: [UInt8]) -> [UInt8] {
        let count = UInt32(bytes.count)
        return [UInt8(count >> 24), UInt8(count >> 16 & 0xFF), UInt8(count >> 8 & 0xFF), UInt8(count & 0xFF)] + bytes
    }

    /// A bounds-checked position in a byte array.
    private struct Cursor {
        struct Truncated: Error {}

        let bytes: [UInt8]
        var offset = 0

        var isAtEnd: Bool { offset == bytes.count }

        mutating func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, bytes.count - offset >= count else { throw Truncated() }
            defer { offset += count }
            return Array(bytes[offset ..< offset + count])
        }

        mutating func string() throws -> [UInt8] {
            let length = try take(4).reduce(0) { $0 << 8 | Int($1) }
            return try take(length)
        }

        mutating func rest() -> [UInt8] {
            defer { offset = bytes.count }
            return Array(bytes[offset...])
        }
    }
}
