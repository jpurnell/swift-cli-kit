// SSHHostKeyP384Tests.swift
// SwiftCLIKitSSH

import Testing
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import SwiftCLIKit
@testable import SwiftCLIKitSSH

/// ECDSA P-384 host keys, read from files `ssh-keygen -t ecdsa -b 384 -N ''` wrote.
///
/// The three fixtures were picked from 1,500 generated keys for the three ways OpenSSH encodes
/// the private scalar, which is an SSH mpint and so not a fixed 48 bytes:
/// `host_ecdsa_p384` (49 bytes: the scalar's top bit is set, so a zero byte leads),
/// `host_ecdsa_p384_scalar48` (48 bytes) and `host_ecdsa_p384_scalar47` (47 bytes: the
/// scalar's top byte is zero and is left out). Each expected public key is `ssh-keygen -y`'s.
@Suite("SSH host key: ECDSA P-384")
struct SSHHostKeyP384Tests {
    private static let fixtures = ["host_ecdsa_p384", "host_ecdsa_p384_scalar48", "host_ecdsa_p384_scalar47"]
    private static let p384 = "ecdsa-sha2-nistp384"

    private static func refusal(_ path: String) -> SSHServer.HostKeyError? {
        do {
            _ = try SSHServer.HostKeySource.filePath(path).privateKey()
            return nil
        } catch {
            return error as? SSHServer.HostKeyError
        }
    }

    private static func malformed(_ path: String, _ detail: String) -> SSHServer.HostKeyError {
        .malformed(path: path, detail: detail)
    }

    // MARK: - Keys ssh-keygen wrote

    @Test("The fixtures cover the three mpint lengths of a P-384 scalar", arguments: zip(fixtures, [49, 48, 47]))
    func fixturesCoverTheScalarEncodings(name: String, scalarLength: Int) throws {
        let file = try ECDSAKeyFile(fixture: name)
        #expect(file.scalar.count == scalarLength)
        #expect(file.publicPoint.count == 97)
        #expect(String(bytes: file.comment, encoding: .utf8) == "test-key")
    }

    @Test("A P-384 key loads, and its public half is the one ssh-keygen -y prints", arguments: fixtures)
    func loadsAndMatchesSSHKeygen(name: String) throws {
        let key = try SSHServer.HostKeySource.filePath(try HostKeyFixtures.copy(name)).privateKey()
        #expect(key.publicKey == (try HostKeyFixtures.publicKey("\(name).pub")))
        #expect(String(openSSHPublicKey: key.publicKey).hasPrefix("\(Self.p384) "))
    }

    @Test("A fixture taken apart and written back loads to the same key", arguments: fixtures)
    func rewrittenFixtureLoads(name: String) throws {
        // The negative tests below rely on this: a file the test model rewrote unchanged is
        // still the file ssh-keygen wrote, so a refusal comes from the field a test altered.
        let file = try ECDSAKeyFile(fixture: name)
        #expect(file.encoded() == (try HostKeyFixtures.decoded(name)))
        let key = try SSHServer.HostKeySource.filePath(try file.write()).privateKey()
        #expect(key.publicKey == (try HostKeyFixtures.publicKey("\(name).pub")))
    }

    @Test("A server given a P-384 key file completes key exchange with that key")
    func p384KeyIsPresented() async throws {
        let server = SSHServer(
            port: 0,
            hostKeySource: .filePath(try HostKeyFixtures.copy("host_ecdsa_p384")),
            configuration: SSHConfiguration(authMode: .publicKey)
        )
        let presented = try await HostKeyFixtures.presentedHostKey(by: server)
        #expect(presented == (try HostKeyFixtures.publicKey("host_ecdsa_p384.pub")))
    }

    @Test("An Ed25519 key file still loads as Ed25519")
    func ed25519StillLoads() throws {
        let key = try SSHServer.HostKeySource.filePath(try HostKeyFixtures.copy("host_ed25519")).privateKey()
        #expect(key.publicKey == (try HostKeyFixtures.publicKey("host_ed25519.pub")))
        #expect(String(openSSHPublicKey: key.publicKey).hasPrefix("ssh-ed25519 "))
    }

    // MARK: - New keys are P-384

    @Test("An ephemeral key is P-384, and a server presents it")
    func ephemeralKeyIsP384() async throws {
        let key = try SSHServer.HostKeySource.generateEphemeral.privateKey()
        #expect(String(openSSHPublicKey: key.publicKey).hasPrefix("\(Self.p384) "))

        let server = SSHServer(port: 0, configuration: SSHConfiguration(authMode: .publicKey))
        let presented = try #require(try await HostKeyFixtures.presentedHostKey(by: server))
        #expect(String(openSSHPublicKey: presented).hasPrefix("\(Self.p384) "))
    }

    // MARK: - Other key types are refused by name

    @Test("The loader says which key types it reads")
    func supportedTypesAreNamed() {
        #expect(SSHServer.HostKeySource.supportedKeyTypes == ["ecdsa-sha2-nistp384", "ssh-ed25519"])
    }

    @Test(
        "P-256 and P-521 keys are refused, and the refusal names the types that are read",
        arguments: zip(["host_ecdsa", "host_ecdsa_p521"], ["ecdsa-sha2-nistp256", "ecdsa-sha2-nistp521"])
    )
    func otherCurvesAreRefused(name: String, type: String) throws {
        let path = try HostKeyFixtures.copy(name)
        let error = try #require(Self.refusal(path))
        #expect(error == .unsupportedKeyType(path: path, type: type))
        let description = String(describing: error)
        #expect(description.contains(type))
        #expect(description.contains("ecdsa-sha2-nistp384"))
        #expect(description.contains("ssh-ed25519"))
        #expect(description.contains(path))
    }

    @Test("A passphrase-protected P-384 key is refused with a reason, not misread")
    func encryptedKeyIsRefused() throws {
        let path = try HostKeyFixtures.copy("host_ecdsa_p384_encrypted")
        #expect(Self.refusal(path) == .encrypted(path: path))
    }

    // MARK: - A file whose fields disagree is refused

    @Test("A public section from one key and a private section from another are refused")
    func mismatchedSectionsAreRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.publicPoint = try ECDSAKeyFile(fixture: "host_ecdsa_p384_scalar48").publicPoint
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its public and private sections name different public keys"))
    }

    @Test("A private section of another key type is refused")
    func mismatchedTypesAreRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.privateType = Array("ecdsa-sha2-nistp256".utf8)
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(
            path, "its public key is ecdsa-sha2-nistp384 but its private key is ecdsa-sha2-nistp256"
        ))
    }

    @Test("A scalar that belongs to another key is refused")
    func scalarOfAnotherKeyIsRefused() throws {
        // Both sections state the first key's point; the scalar is the second key's. The 48-byte
        // fixture's scalar replaces the 49-byte one, so the padding is recomputed.
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.scalar = try ECDSAKeyFile(fixture: "host_ecdsa_p384_scalar48").scalar
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its private key does not produce its public key"))
    }

    @Test("A curve name other than nistp384 is refused", arguments: [true, false])
    func wrongCurveNameIsRefused(inPublicSection: Bool) throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        if inPublicSection {
            file.publicCurve = Array("nistp256".utf8)
        } else {
            file.privateCurve = Array("nistp256".utf8)
        }
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its key type is ecdsa-sha2-nistp384 but its curve is nistp256"))
    }

    @Test("A 96-byte point is refused")
    func shortPointIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.publicPoint.removeLast()
        file.privatePoint.removeLast()
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its public point is not a 97-byte uncompressed P-384 point"))
    }

    @Test("A 98-byte point is refused")
    func longPointIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.publicPoint.append(0)
        file.privatePoint.append(0)
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its public point is not a 97-byte uncompressed P-384 point"))
    }

    @Test("A compressed point is refused, though it names the same key")
    func compressedPointIsRefused() throws {
        // SEC 1 §2.3.3: 0x02 or 0x03 by the parity of y, then x. It is the right point in a
        // form OpenSSH does not write and swift-nio-ssh does not put on the wire.
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        let yIsOdd = try #require(file.publicPoint.last) & 1 == 1
        let compressed = [UInt8(yIsOdd ? 0x03 : 0x02)] + file.publicPoint[1...48]
        #expect(compressed.count == 49)
        file.publicPoint = compressed
        file.privatePoint = compressed
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its public point is not a 97-byte uncompressed P-384 point"))
    }

    @Test("A 97-byte point without the uncompressed marker is refused")
    func unmarkedPointIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.publicPoint[0] = 0x02
        file.privatePoint[0] = 0x02
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its public point is not a 97-byte uncompressed P-384 point"))
    }

    @Test("A point that is not on the curve is refused")
    func pointOffTheCurveIsRefused() throws {
        // The right length and marker, stated identically in both sections, but with one bit of
        // y changed. Nothing derives this point from the scalar, so the comparison refuses it.
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.publicPoint[96] ^= 0x01
        file.privatePoint[96] ^= 0x01
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its private key does not produce its public key"))
    }

    @Test("Bytes after the public key are refused")
    func trailingPublicBytesAreRefused() throws {
        // A fourth, empty string after the point, with the public key's own length grown to
        // hold it: 15 bytes of magic, two "none" strings, empty KDF options and the key count
        // come before that length.
        var bytes = try ECDSAKeyFile(fixture: "host_ecdsa_p384").encoded()
        let blobLengthOffset = 15 + 8 + 8 + 4 + 4
        let blobLength = bytes[blobLengthOffset ..< blobLengthOffset + 4].reduce(0) { $0 << 8 | Int($1) }
        bytes.insert(contentsOf: [0, 0, 0, 0], at: blobLengthOffset + 4 + blobLength)
        let grown = blobLength + 4
        bytes.replaceSubrange(
            blobLengthOffset ..< blobLengthOffset + 4,
            with: [UInt8(grown >> 24), UInt8(grown >> 16 & 0xFF), UInt8(grown >> 8 & 0xFF), UInt8(grown & 0xFF)]
        )
        let path = try HostKeyFixtures.temporaryFile(HostKeyFixtures.armored(bytes))
        #expect(Self.refusal(path) == Self.malformed(path, "bytes follow its public key"))
    }

    // MARK: - The scalar is an mpint, read exactly

    private static let mpintRefusal = "its private scalar is not a positive SSH mpint of at most 48 bytes"

    @Test("A scalar with its top bit set and no leading zero is a negative mpint, and refused")
    func negativeMpintIsRefused() throws {
        // Constructed by hand: the 49-byte fixture's scalar with its leading zero removed.
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        #expect(file.scalar.first == 0)
        file.scalar.removeFirst()
        #expect(try #require(file.scalar.first) >= 0x80)
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, Self.mpintRefusal))
    }

    @Test("A scalar with a leading zero it does not need is refused", arguments: ["host_ecdsa_p384_scalar48", "host_ecdsa_p384_scalar47", "host_ecdsa_p384"])
    func paddedMpintIsRefused(name: String) throws {
        // Constructed by hand: RFC 4251 §5 forbids unnecessary leading zero bytes in an mpint,
        // and OpenSSH never writes one.
        var file = try ECDSAKeyFile(fixture: name)
        file.scalar.insert(0, at: 0)
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, Self.mpintRefusal))
    }

    @Test("An empty scalar, which is zero, is refused")
    func zeroScalarIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.scalar = []
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, Self.mpintRefusal))
    }

    @Test("A scalar of more than 48 bytes is refused")
    func oversizedScalarIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.scalar = [0x01] + [UInt8](repeating: 0, count: 48)
        file.repad()
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, Self.mpintRefusal))
    }

    @Test("A well-formed scalar that is not below the group order is refused")
    func scalarAboveTheOrderIsRefused() throws {
        // 2^384 - 1 as an mpint: a zero byte, then 48 bytes of 0xFF. The P-384 order is smaller.
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.scalar = [0x00] + [UInt8](repeating: 0xFF, count: 48)
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its private scalar is not a valid P-384 private key"))
    }

    // MARK: - Padding and truncation

    @Test("Padding that is not 1, 2, 3, … is refused")
    func badPaddingIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        #expect(file.padding == [1, 2, 3, 4, 5, 6, 7])
        file.padding[6] = 8
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its padding is not 1, 2, 3, …"))
    }

    @Test("A full block of padding is refused")
    func excessPaddingIsRefused() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384_scalar48")
        #expect(file.padding.isEmpty)
        file.padding = [1, 2, 3, 4, 5, 6, 7, 8]
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "its padding is not 1, 2, 3, …"))
    }

    @Test("Check integers that differ are refused")
    func checkIntegersAreCompared() throws {
        var file = try ECDSAKeyFile(fixture: "host_ecdsa_p384")
        file.checkTwo[0] ^= 0xFF
        let path = try file.write()
        #expect(Self.refusal(path) == Self.malformed(path, "check integers differ"))
    }

    @Test("A file cut short is refused, wherever it is cut")
    func truncatedFileIsRefused() throws {
        let bytes = try HostKeyFixtures.decoded("host_ecdsa_p384")
        // Every cut leaves some length-prefixed field promising more bytes than remain.
        for length in stride(from: 15, to: bytes.count, by: 7) {
            let path = try HostKeyFixtures.temporaryFile(HostKeyFixtures.armored(Array(bytes[..<length])))
            #expect(
                Self.refusal(path) == Self.malformed(path, "it ends part-way through a field"),
                "a file cut to \(length) of \(bytes.count) bytes"
            )
        }
    }
}
