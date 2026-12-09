// SSHHostKeyTests.swift
// SwiftCLIKitSSH

import Testing
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import SwiftCLIKit
@testable import SwiftCLIKitSSH

/// `HostKeySource.filePath` used to be accepted and ignored: `bindListener` generated a fresh
/// Ed25519 key whichever source was named, so a server presented a new identity on every start
/// and its clients had no way to tell it from an impersonator.
@Suite("SSH host key")
struct SSHHostKeyTests {

    // MARK: - The named key is the key presented

    @Test("A server given .filePath presents that file's key to clients")
    func filePathKeyIsPresented() async throws {
        let server = SSHServer(
            port: 0,
            hostKeySource: .filePath(try HostKeyFixtures.copy("host_ed25519")),
            configuration: SSHConfiguration(authMode: .publicKey)
        )
        let presented = try await HostKeyFixtures.presentedHostKey(by: server)
        #expect(presented == (try HostKeyFixtures.publicKey("host_ed25519.pub")))
    }

    @Test("Loading the same file twice yields the same key")
    func filePathKeyIsStable() throws {
        let source = SSHServer.HostKeySource.filePath(try HostKeyFixtures.copy("host_ed25519"))
        #expect(try source.privateKey().publicKey == source.privateKey().publicKey)
        #expect(try source.privateKey().publicKey == HostKeyFixtures.publicKey("host_ed25519.pub"))
    }

    @Test("An ephemeral source yields a different key each time")
    func ephemeralKeysDiffer() throws {
        let source = SSHServer.HostKeySource.generateEphemeral
        #expect(try source.privateKey().publicKey != source.privateKey().publicKey)
    }

    // MARK: - A key that cannot be used stops the server; it never falls back to an ephemeral one

    @Test("A missing file stops the server before it listens")
    func missingFileStopsTheServer() async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("SSHHostKeyTests-missing-\(UUID().uuidString)").path
        let server = SSHServer(
            port: 0,
            hostKeySource: .filePath(path),
            configuration: SSHConfiguration(authMode: .publicKey)
        )
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        await #expect(throws: SSHServer.HostKeyError.unreadable(path: path)) {
            _ = try await server.bindListener(group: group) { _, _ in }
        }
        try await group.shutdownGracefully()
    }

    @Test("A key file others can read is refused, as OpenSSH refuses it")
    func openPermissionsAreRefused() throws {
        let path = try HostKeyFixtures.copy("host_ed25519", mode: 0o644)
        #expect(throws: SSHServer.HostKeyError.permissionsTooOpen(path: path, mode: 0o644)) {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
        }
    }

    @Test("A file that is not an OpenSSH private key is refused")
    func notAKeyIsRefused() throws {
        let path = try HostKeyFixtures.temporaryFile("this is not a key\n")
        #expect(throws: SSHServer.HostKeyError.notOpenSSHPrivateKey(path: path)) {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
        }
    }

    @Test("A passphrase-protected key is refused with a reason, not misread")
    func encryptedKeyIsRefused() throws {
        let path = try HostKeyFixtures.copy("host_ed25519_encrypted")
        #expect(throws: SSHServer.HostKeyError.encrypted(path: path)) {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
        }
    }

    @Test("A key type the loader does not read is named in the refusal")
    func unsupportedTypeIsNamed() throws {
        let path = try HostKeyFixtures.copy("host_ecdsa")
        #expect(throws: SSHServer.HostKeyError.unsupportedKeyType(path: path, type: "ecdsa-sha2-nistp256")) {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
        }
    }

    @Test("A key whose check integers disagree is refused as malformed")
    func corruptedKeyIsRefused() throws {
        // Rebuild the fixture with its second check integer altered. The private section of an
        // unencrypted key starts with two equal uint32s; a reader that skips comparing them
        // would accept a file damaged in exactly the bytes that exist to detect damage.
        let url = try #require(
            Bundle.module.url(forResource: "host_ed25519", withExtension: nil, subdirectory: "Fixtures")
        )
        let armored = try String(contentsOf: url, encoding: .utf8)
        let body = armored.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined()
        var bytes = try #require(Data(base64Encoded: body))
        let checkIntOffset = try #require(Self.privateSectionOffset(in: bytes)) + 4
        bytes[checkIntOffset] ^= 0xFF
        let rearmored = "-----BEGIN OPENSSH PRIVATE KEY-----\n"
            + bytes.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n-----END OPENSSH PRIVATE KEY-----\n"
        let path = try HostKeyFixtures.temporaryFile(rearmored)

        #expect(throws: SSHServer.HostKeyError.malformed(path: path, detail: "check integers differ")) {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
        }
    }

    /// Where the private section's bytes start in a decoded, unencrypted, single-key file:
    /// past the magic, three strings (cipher, KDF, KDF options), the key count, the public key
    /// string, and the private section's own length.
    private static func privateSectionOffset(in bytes: Data) -> Int? {
        var offset = 15   // "openssh-key-v1\0"
        func skipString() -> Bool {
            guard offset + 4 <= bytes.count else { return false }
            let length = bytes[bytes.startIndex + offset ..< bytes.startIndex + offset + 4]
                .reduce(0) { $0 << 8 | Int($1) }
            offset += 4 + length
            return offset <= bytes.count
        }
        guard skipString(), skipString(), skipString() else { return nil }
        offset += 4       // number of keys
        guard skipString() else { return nil }
        offset += 4       // private section length
        return offset + 4 <= bytes.count ? offset : nil
    }
}
