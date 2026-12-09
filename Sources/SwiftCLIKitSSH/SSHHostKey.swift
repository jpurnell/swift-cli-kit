// SSHHostKey.swift
// SwiftCLIKitSSH
//
// Loading the server's host key. A server that presents a new key on every start cannot be told
// apart from an impersonator, and its users learn to accept the warning that would have caught
// one — so a key file that cannot be used stops the server rather than falling back to an
// ephemeral key.

import Foundation
import Crypto
@preconcurrency import NIOSSH

extension SSHServer {
    /// Why a host key file could not be used.
    ///
    /// Thrown by ``SSHServer/start(sessionHandler:)`` before the server listens. There is no
    /// fallback to an ephemeral key: a server that was told which key to present, and presents
    /// another, is the failure this error exists to prevent.
    public enum HostKeyError: Error, Equatable, Sendable {
        /// The file does not exist or could not be read.
        case unreadable(path: String)
        /// The file's mode lets someone other than its owner read or write it.
        ///
        /// OpenSSH refuses such a key for the same reason: a host key that others can read is
        /// a host key others can present. `chmod 600` the file.
        case permissionsTooOpen(path: String, mode: Int)
        /// The file is not an OpenSSH private key.
        case notOpenSSHPrivateKey(path: String)
        /// The key is protected by a passphrase, which a server starting unattended cannot enter.
        ///
        /// Host keys are conventionally stored without one and protected by file mode instead;
        /// `ssh-keygen -p -N "" -f <path>` removes it.
        case encrypted(path: String)
        /// The key is of a type this loader does not read.
        ///
        /// ``SSHServer/HostKeySource/supportedKeyTypes`` lists the types that are read:
        /// `ecdsa-sha2-nistp384` and `ssh-ed25519`. ECDSA P-256 and P-521 keys are refused
        /// although swift-nio-ssh could present them; see ``SSHServer/HostKeySource/filePath(_:)``.
        case unsupportedKeyType(path: String, type: String)
        /// The file claims to be an OpenSSH private key but its contents are inconsistent.
        case malformed(path: String, detail: String)
    }
}

extension SSHServer.HostKeyError: CustomStringConvertible {
    /// A sentence saying what is wrong with the file and, where there is one, what to do.
    public var description: String {
        switch self {
        case .unreadable(let path):
            return "The host key file \(path) does not exist or could not be read."
        case .permissionsTooOpen(let path, let mode):
            let octal = String(mode, radix: 8)
            return "The host key file \(path) has mode \(octal), which lets others read or write it; chmod 600 it."
        case .notOpenSSHPrivateKey(let path):
            return "The host key file \(path) is not an OpenSSH private key."
        case .encrypted(let path):
            return "The host key file \(path) is protected by a passphrase, which a server cannot enter."
        case .unsupportedKeyType(let path, let type):
            let supported = SSHServer.HostKeySource.supportedKeyTypes.joined(separator: " and ")
            return "The host key file \(path) holds a key of type \(type); the key types read are \(supported)."
        case .malformed(let path, let detail):
            return "The host key file \(path) is malformed: \(detail)."
        }
    }
}

extension SSHServer.HostKeySource {
    /// The SSH key types ``filePath(_:)`` reads, strongest first: `ecdsa-sha2-nistp384`, then
    /// `ssh-ed25519`.
    ///
    /// A file holding any other type stops the server with
    /// ``SSHServer/HostKeyError/unsupportedKeyType(path:type:)``.
    public static let supportedKeyTypes: [String] = OpenSSHHostKeyFile.KeyType.allCases.map(\.rawValue)

    /// The private key this source names.
    ///
    /// - Returns: A fresh ECDSA P-384 key for ``generateEphemeral``; the file's key, of the
    ///   type the file holds, for ``filePath(_:)``.
    /// - Throws: ``SSHServer/HostKeyError`` when the file cannot be used.
    func privateKey() throws -> NIOSSHPrivateKey {
        switch self {
        case .generateEphemeral:
            return NIOSSHPrivateKey(p384Key: .init())
        case .filePath(let path):
            return try OpenSSHHostKeyFile(path: path).load()
        }
    }
}

/// Reads an unencrypted ECDSA P-384 or Ed25519 key in OpenSSH's own format: what
/// `ssh-keygen -t ecdsa -b 384` and `ssh-keygen -t ed25519` write. The format is specified in
/// OpenSSH's `PROTOCOL.key`.
struct OpenSSHHostKeyFile {
    /// The key types read, strongest first. The raw value is the SSH key type name.
    enum KeyType: String, CaseIterable {
        case ecdsaP384 = "ecdsa-sha2-nistp384"
        case ed25519 = "ssh-ed25519"
    }

    /// The file to read.
    let path: String

    private static let beginMarker = "-----BEGIN OPENSSH PRIVATE KEY-----"
    private static let endMarker = "-----END OPENSSH PRIVATE KEY-----"
    private static let magic = Array("openssh-key-v1\u{0}".utf8)
    /// The curve name an `ecdsa-sha2-nistp384` key carries beside its type (RFC 5656 §3.1).
    private static let p384CurveName = "nistp384"
    /// A P-384 coordinate, and so a P-384 private scalar, is 48 bytes.
    private static let p384ScalarLength = 48
    /// An uncompressed P-384 point (SEC 1 §2.3.3): the byte 0x04, then x and y.
    private static let p384PointLength = 1 + 2 * p384ScalarLength
    private static let uncompressedPointMarker: UInt8 = 0x04
    /// An Ed25519 key file is about 400 bytes and a P-384 one about 600. Anything far larger
    /// is not one, and is not read.
    private static let maximumFileSize = 64 * 1024

    /// Loads the key, checking the file's mode, armor, structure and internal consistency.
    /// - Returns: The key.
    /// - Throws: ``SSHServer/HostKeyError`` for the first check the file fails.
    func load() throws -> NIOSSHPrivateKey {
        let data = try readOwnerOnlyFile()

        guard let text = String(data: data, encoding: .utf8) else {
            throw SSHServer.HostKeyError.notOpenSSHPrivateKey(path: path)
        }
        let armored = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard armored.hasPrefix(Self.beginMarker), armored.hasSuffix(Self.endMarker) else {
            throw SSHServer.HostKeyError.notOpenSSHPrivateKey(path: path)
        }
        let body = armored.split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("-----") }
            .joined()
        guard let decoded = Data(base64Encoded: body) else {
            throw malformed("its body is not base64")
        }

        var reader = SSHWireReader(Array(decoded))
        guard reader.consume(Self.magic) else {
            throw SSHServer.HostKeyError.notOpenSSHPrivateKey(path: path)
        }
        let cipher = try field(reader.string())
        let kdf = try field(reader.string())
        _ = try field(reader.bytes())   // KDF options: empty when unencrypted
        guard cipher == "none", kdf == "none" else {
            throw SSHServer.HostKeyError.encrypted(path: path)
        }
        let keyCount = try field(reader.uint32())
        guard keyCount == 1 else {
            throw malformed("it holds \(keyCount) keys, not one")
        }

        // The public key comes first and unencrypted, so the type is known before the private
        // section is read.
        var publicBlob = SSHWireReader(try field(reader.bytes()))
        let publicType = try field(publicBlob.string())
        guard let keyType = KeyType(rawValue: publicType) else {
            throw SSHServer.HostKeyError.unsupportedKeyType(path: path, type: publicType)
        }
        switch keyType {
        case .ed25519:
            return try loadEd25519(publicBlob: &publicBlob, file: &reader)
        case .ecdsaP384:
            return try loadP384(publicBlob: &publicBlob, file: &reader)
        }
    }

    /// The rest of an `ssh-ed25519` key: the 32-byte public key, then a private section
    /// holding it again and the seed.
    private func loadEd25519(publicBlob: inout SSHWireReader, file: inout SSHWireReader) throws -> NIOSSHPrivateKey {
        let publicKey = try field(publicBlob.bytes())

        var section = try privateSection(of: &file, publicType: KeyType.ed25519.rawValue)
        let privatePublicKey = try field(section.bytes())
        // Ed25519's private field is the 32-byte seed followed by the 32-byte public key.
        let secret = try field(section.bytes())
        _ = try field(section.string())   // comment
        guard section.remainingIsPadding() else { throw malformed("its padding is not 1, 2, 3, …") }

        guard publicKey.count == 32, privatePublicKey == publicKey,
              secret.count == 64, Array(secret[32...]) == publicKey else {
            throw malformed("its key fields have the wrong lengths or disagree")
        }
        let signingKey: Curve25519.Signing.PrivateKey
        do {
            signingKey = try Curve25519.Signing.PrivateKey(rawRepresentation: secret[..<32])
        } catch {
            throw malformed("its private key is not a valid Ed25519 seed")
        }
        guard Array(signingKey.publicKey.rawRepresentation) == publicKey else {
            throw malformed("its private key does not produce its public key")
        }
        return NIOSSHPrivateKey(ed25519Key: signingKey)
    }

    /// The rest of an `ecdsa-sha2-nistp384` key: the curve name and the public point, then a
    /// private section holding both again and the private scalar as an mpint.
    private func loadP384(publicBlob: inout SSHWireReader, file: inout SSHWireReader) throws -> NIOSSHPrivateKey {
        let type = KeyType.ecdsaP384.rawValue
        let publicCurve = try field(publicBlob.string())
        let publicPoint = try field(publicBlob.bytes())
        guard publicBlob.isAtEnd else { throw malformed("bytes follow its public key") }

        var section = try privateSection(of: &file, publicType: type)
        let privateCurve = try field(section.string())
        let privatePoint = try field(section.bytes())
        let scalarField = try field(section.bytes())
        _ = try field(section.string())   // comment
        guard section.remainingIsPadding() else { throw malformed("its padding is not 1, 2, 3, …") }

        for curve in [publicCurve, privateCurve] where curve != Self.p384CurveName {
            throw malformed("its key type is \(type) but its curve is \(curve)")
        }
        // Only the uncompressed form: it is what OpenSSH writes and what goes on the wire, and
        // the comparison with the derived key below is byte for byte.
        guard publicPoint.count == Self.p384PointLength, publicPoint.first == Self.uncompressedPointMarker else {
            throw malformed("its public point is not a \(Self.p384PointLength)-byte uncompressed P-384 point")
        }
        guard privatePoint == publicPoint else {
            throw malformed("its public and private sections name different public keys")
        }
        guard let scalar = Self.fixedWidth(mpint: scalarField, width: Self.p384ScalarLength) else {
            throw malformed("its private scalar is not a positive SSH mpint of at most \(Self.p384ScalarLength) bytes")
        }
        let signingKey: P384.Signing.PrivateKey
        do {
            signingKey = try P384.Signing.PrivateKey(rawRepresentation: scalar)
        } catch {
            throw malformed("its private scalar is not a valid P-384 private key")
        }
        guard Array(signingKey.publicKey.x963Representation) == publicPoint else {
            throw malformed("its private key does not produce its public key")
        }
        return NIOSSHPrivateKey(p384Key: signingKey)
    }

    /// The private section, read as far as every key type shares: the two check integers and
    /// the key type, which must be the public key's.
    private func privateSection(of file: inout SSHWireReader, publicType: String) throws -> SSHWireReader {
        var section = SSHWireReader(try field(file.bytes()))
        guard file.isAtEnd else { throw malformed("bytes follow the private section") }

        // Two equal integers open the private section; for an encrypted key, they are how a
        // wrong passphrase is detected, and for any key, how damage is.
        let checkOne = try field(section.uint32())
        let checkTwo = try field(section.uint32())
        guard checkOne == checkTwo else { throw malformed("check integers differ") }

        let privateType = try field(section.string())
        guard privateType == publicType else {
            throw malformed("its public key is \(publicType) but its private key is \(privateType)")
        }
        return section
    }

    /// A positive SSH mpint (RFC 4251 §5) as a big-endian integer of exactly `width` bytes.
    ///
    /// An mpint is two's complement with no unnecessary leading bytes, so the same 48-byte
    /// scalar is written three ways: with a leading zero byte when its top bit is set (49
    /// bytes), as it is (48), or without its leading zero bytes when it has any (47 or fewer).
    /// All three are read. Anything else is refused rather than repaired: zero (no bytes), a
    /// negative value (top bit set, no leading zero), a leading zero the value does not need,
    /// and a magnitude longer than `width`.
    /// - Returns: The magnitude, left-padded with zeros to `width` bytes, or `nil`.
    static func fixedWidth(mpint: [UInt8], width: Int) -> [UInt8]? {
        guard let first = mpint.first, first & 0x80 == 0 else { return nil }
        var magnitude = mpint[...]
        if first == 0 {
            magnitude = mpint.dropFirst()
            guard let top = magnitude.first, top & 0x80 != 0 else { return nil }
        }
        guard magnitude.count <= width else { return nil }
        return [UInt8](repeating: 0, count: width - magnitude.count) + magnitude
    }

    /// The file's bytes, once its mode shows that only its owner can read or write it.
    private func readOwnerOnlyFile() throws -> Data {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: path)
        } catch {
            throw SSHServer.HostKeyError.unreadable(path: path)
        }
        guard let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue,
              let size = (attributes[.size] as? NSNumber)?.intValue else {
            throw SSHServer.HostKeyError.unreadable(path: path)
        }
        guard mode & 0o077 == 0 else {
            throw SSHServer.HostKeyError.permissionsTooOpen(path: path, mode: mode & 0o777)
        }
        guard size <= Self.maximumFileSize else {
            throw malformed("it is \(size) bytes, larger than any key file")
        }
        guard let data = FileManager.default.contents(atPath: path) else {
            throw SSHServer.HostKeyError.unreadable(path: path)
        }
        return data
    }

    /// A field the reader returned, or a "truncated" refusal when it ran out of bytes.
    private func field<T>(_ value: T?) throws -> T {
        guard let value else { throw malformed("it ends part-way through a field") }
        return value
    }

    private func malformed(_ detail: String) -> SSHServer.HostKeyError {
        .malformed(path: path, detail: detail)
    }
}

/// Reads SSH wire encoding (RFC 4251 §5): big-endian `uint32`s, and strings as a `uint32`
/// length followed by that many bytes. Every read is bounds-checked and returns `nil` rather
/// than reading past the end.
struct SSHWireReader {
    private let buffer: [UInt8]
    private var offset = 0

    init(_ bytes: [UInt8]) {
        self.buffer = bytes
    }

    /// Whether every byte has been read.
    var isAtEnd: Bool { offset == buffer.count }

    /// Consumes `expected` if the bytes at the current position match it.
    mutating func consume(_ expected: [UInt8]) -> Bool {
        guard buffer.count - offset >= expected.count,
              Array(buffer[offset ..< offset + expected.count]) == expected else { return false }
        offset += expected.count
        return true
    }

    /// Reads a big-endian `uint32`.
    mutating func uint32() -> UInt32? {
        guard buffer.count - offset >= 4 else { return nil }
        let value = buffer[offset ..< offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        offset += 4
        return value
    }

    /// Reads a length-prefixed byte string.
    mutating func bytes() -> [UInt8]? {
        let start = offset
        guard let length = uint32(), UInt64(length) <= UInt64(buffer.count - offset) else {
            offset = start
            return nil
        }
        let count = Int(length)
        let value = Array(buffer[offset ..< offset + count])
        offset += count
        return value
    }

    /// Reads a length-prefixed string as UTF-8.
    mutating func string() -> String? {
        guard let value = bytes() else { return nil }
        return String(bytes: value, encoding: .utf8)
    }

    /// Whether the unread bytes are OpenSSH's deterministic padding: 1, 2, 3, … — and fewer
    /// than a cipher block, which is 8 bytes for an unencrypted key.
    func remainingIsPadding() -> Bool {
        let padding = buffer[offset...]
        guard padding.count < 8 else { return false }
        return padding.enumerated().allSatisfy { Int($0.element) == $0.offset + 1 }
    }
}
