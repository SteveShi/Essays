//
//  VaultCrypto.swift
//  Essays
//
//  Cryptographic primitives for the sharded local vault.
//  Pure Apple-native stack: CryptoKit + CommonCrypto + Security + Compression.
//

import CommonCrypto
import Compression
import CryptoKit
import Foundation
import Security

// MARK: - Metadata

enum VaultEncryptionMode: String, Codable, Sendable {
    case none
    case aes256GCM
}

/// A password/recovery key slot: the DEK sealed by a KEK derived from a user secret.
struct WrappedKeySlot: Codable, Equatable, Sendable {
    /// Base64 of the 32-byte PBKDF2 salt.
    let saltBase64: String
    /// Base64 of the `AES.GCM.SealedBox.combined` representation of the wrapped DEK.
    let wrappedDEKBase64: String
}

struct VaultMeta: Codable, Equatable, Sendable {
    var schemaVersion: Int = 1
    var vaultID: UUID
    var createdAt: Date
    var updatedAt: Date
    var encryptionMode: VaultEncryptionMode
    var keyVersion: UInt32
    var kdfIterations: Int = VaultCrypto.defaultKDFIterations
    var passwordSlot: WrappedKeySlot?
    var recoverySlot: WrappedKeySlot?

    var isEncrypted: Bool { encryptionMode == .aes256GCM }
}

// MARK: - Errors

enum VaultCryptoError: Error, LocalizedError, Sendable {
    case invalidMagic
    case unsupportedVersion
    case decryptionFailed
    case keyRequired
    case compressionFailed
    case decompressionFailed
    case kdfFailed
    case invalidPassword
    case invalidRecoveryKey
    case invalidMetadata

    var errorDescription: String? {
        switch self {
        case .invalidMagic:
            return String(
                localized: "This file is not a valid Essays vault file.",
                comment: "Vault error: file header magic mismatch")
        case .unsupportedVersion:
            return String(
                localized: "This vault file was written by a newer version of Essays.",
                comment: "Vault error: unsupported envelope or metadata schema version")
        case .decryptionFailed:
            return String(
                localized: "The vault data could not be decrypted.",
                comment: "Vault error: authenticated decryption failed")
        case .keyRequired:
            return String(
                localized: "This vault is encrypted. Unlock it before continuing.",
                comment: "Vault error: an encryption key is required")
        case .compressionFailed:
            return String(
                localized: "The vault data could not be compressed.",
                comment: "Vault error: LZFSE compression failed")
        case .decompressionFailed:
            return String(
                localized: "The vault data could not be decompressed.",
                comment: "Vault error: LZFSE decompression failed")
        case .kdfFailed:
            return String(
                localized: "The vault key could not be derived on this device.",
                comment: "Vault error: PBKDF2 key derivation failed")
        case .invalidPassword:
            return String(
                localized: "The vault password is incorrect.",
                comment: "Vault error: password slot unwrap failed")
        case .invalidRecoveryKey:
            return String(
                localized: "The recovery key is incorrect.",
                comment: "Vault error: recovery slot unwrap failed")
        case .invalidMetadata:
            return String(
                localized: "The vault metadata is missing or damaged.",
                comment: "Vault error: vault.meta unreadable")
        }
    }
}

// MARK: - Crypto

/// Static, stateless cryptographic helpers for the sharded vault format.
enum VaultCrypto {

    /// Envelope header layout: `MAGIC(4) | FLAGS(1) | KEY_VERSION(4, big-endian)`.
    private static let headerByteCount = 9
    private static let encryptedFlag: UInt8 = 0x01
    private static let compressedFlag: UInt8 = 0x02

    static let defaultKDFIterations = 600_000

    /// Hard ceiling for a single decompressed payload, guarding against forged length prefixes.
    static let maxUncompressedByteCount = 256 * 1024 * 1024

    /// "ESV1" — Essays Vault, envelope format 1.
    static let envelopeMagic = Data([0x45, 0x53, 0x56, 0x31])

    private static let recoveryKeyAlphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let recoveryKeyLength = 24
    private static let recoveryKeyGroupSize = 4

    // MARK: Randomness & keys

    /// Cryptographically secure random bytes backed by the system RNG.
    static func randomBytes(_ count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: count)
        let status: OSStatus = bytes.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        // Randomness is key material; a failure here is as fatal as a failed derivation.
        guard status == errSecSuccess else { throw VaultCryptoError.kdfFailed }
        return Data(bytes)
    }

    /// A fresh 256-bit data encryption key.
    static func generateDEK() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    static func symmetricKeyData(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    // MARK: Recovery key

    /// Generates a 24-character unambiguous Crockford Base32 recovery key, grouped as `XXXX-XXXX-…`.
    static func generateRecoveryKey() throws -> String {
        let alphabetCount = recoveryKeyAlphabet.count
        // Rejection sampling in Int space avoids UInt8(256) overflow when alphabetCount divides 256.
        let unbiasedLimit = 256 - (256 % alphabetCount)
        var characters: [Character] = []
        characters.reserveCapacity(recoveryKeyLength)
        while characters.count < recoveryKeyLength {
            let bytes = try randomBytes(recoveryKeyLength)
            for byte in bytes where Int(byte) < unbiasedLimit {
                let index = Int(byte) % alphabetCount
                characters.append(recoveryKeyAlphabet[index])
                if characters.count == recoveryKeyLength { break }
            }
        }
        var grouped: [String] = []
        var cursor = 0
        while cursor < characters.count {
            let end = min(cursor + recoveryKeyGroupSize, characters.count)
            grouped.append(String(characters[cursor..<end]))
            cursor = end
        }
        return grouped.joined(separator: "-")
    }

    /// Removes whitespace and dashes and upper-cases the result so user input matches generated keys.
    static func normalizeRecoveryKey(_ raw: String) -> String {
        raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    // MARK: Key derivation

    /// PBKDF2-HMAC-SHA256, 32 bytes out.
    static func deriveKEK(
        secret: String,
        salt: Data,
        iterations: Int = defaultKDFIterations
    ) throws -> SymmetricKey {
        guard iterations > 0, iterations <= Int(UInt32.max), !salt.isEmpty else {
            throw VaultCryptoError.kdfFailed
        }
        let keyByteCount = 32
        let passwordBytes = secret.utf8.map { Int8(bitPattern: $0) }
        var derived = [UInt8](repeating: 0, count: keyByteCount)

        let status: Int32 = derived.withUnsafeMutableBytes { output in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes,
                    passwordBytes.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                    saltBuffer.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    output.bindMemory(to: UInt8.self).baseAddress,
                    keyByteCount
                )
            }
        }
        guard status == kCCSuccess else { throw VaultCryptoError.kdfFailed }
        return SymmetricKey(data: Data(derived))
    }

    // MARK: Key wrapping

    /// Seals the DEK under a KEK derived from `secret`, binding the slot label into the AAD.
    static func wrapDEK(
        _ dek: SymmetricKey,
        secret: String,
        iterations: Int = defaultKDFIterations,
        slotLabel: String
    ) throws -> WrappedKeySlot {
        let salt = try randomBytes(32)
        let kek = try deriveKEK(secret: secret, salt: salt, iterations: iterations)
        let sealed = try AES.GCM.seal(
            symmetricKeyData(dek),
            using: kek,
            authenticating: Data(slotLabel.utf8))
        return WrappedKeySlot(
            saltBase64: salt.base64EncodedString(),
            wrappedDEKBase64: sealed.combinedData.base64EncodedString())
    }

    /// Reverses `wrapDEK`. A wrong secret fails GCM authentication.
    static func unwrapDEK(
        slot: WrappedKeySlot,
        secret: String,
        iterations: Int,
        slotLabel: String
    ) throws -> SymmetricKey {
        guard
            let salt = Data(base64Encoded: slot.saltBase64),
            let wrapped = Data(base64Encoded: slot.wrappedDEKBase64),
            !salt.isEmpty
        else {
            throw VaultCryptoError.invalidMetadata
        }

        let kek = try deriveKEK(secret: secret, salt: salt, iterations: iterations)
        let failure: VaultCryptoError =
            slotLabel.localizedCaseInsensitiveContains("recovery")
            ? .invalidRecoveryKey
            : .invalidPassword
        do {
            let box = try AES.GCM.SealedBox(combined: wrapped)
            let dekData = try AES.GCM.open(box, using: kek, authenticating: Data(slotLabel.utf8))
            guard dekData.count == 32 else { throw failure }
            return SymmetricKey(data: dekData)
        } catch {
            throw failure
        }
    }

    // MARK: Envelope

    /// Wraps `plaintext` in an `ESV1` envelope, optionally compressing and/or encrypting the body.
    static func sealEnvelope(
        _ plaintext: Data,
        key: SymmetricKey?,
        keyVersion: UInt32 = 1,
        compress: Bool = true,
        aad: Data = Data()
    ) throws -> Data {
        var body = plaintext
        var flags: UInt8 = 0

        if compress, let compressed = lzfseCompress(plaintext), compressed.count < plaintext.count {
            body = compressed
            flags |= compressedFlag
        }
        if key != nil {
            flags |= encryptedFlag
        }

        var header = Data(capacity: headerByteCount)
        header.append(envelopeMagic)
        header.append(flags)
        var versionBigEndian = keyVersion.bigEndian
        header.append(contentsOf: withUnsafeBytes(of: &versionBigEndian) { Data($0) })

        var payload = body
        if let key {
            // Header and caller AAD are both authenticated, binding the file name and version.
            let sealed = try AES.GCM.seal(body, using: key, authenticating: header + aad)
            let nonceData = sealed.nonce.withUnsafeBytes { Data($0) }
            // nonce ‖ ciphertext ‖ tag — identical to `AES.GCM.SealedBox.combined`.
            payload = nonceData + sealed.ciphertext + sealed.tag
        }

        var envelope = Data(capacity: header.count + payload.count)
        envelope.append(header)
        envelope.append(payload)
        return envelope
    }

    /// Parses and authenticates an `ESV1` envelope produced by `sealEnvelope`.
    static func openEnvelope(
        _ data: Data,
        key: SymmetricKey?,
        aad: Data = Data()
    ) throws -> Data {
        guard data.count >= headerByteCount else { throw VaultCryptoError.invalidMagic }

        let headerBytes = [UInt8](data.prefix(headerByteCount))
        let header = Data(headerBytes)
        guard header.prefix(envelopeMagic.count) == envelopeMagic else {
            throw VaultCryptoError.invalidMagic
        }

        let flags = headerBytes[4]
        let isEncrypted = flags & encryptedFlag != 0
        let isCompressed = flags & compressedFlag != 0

        var payload = Data(data.dropFirst(headerByteCount))
        if isEncrypted {
            guard let key else { throw VaultCryptoError.keyRequired }
            do {
                let box = try AES.GCM.SealedBox(combined: payload)
                payload = try AES.GCM.open(box, using: key, authenticating: header + aad)
            } catch {
                throw VaultCryptoError.decryptionFailed
            }
        }

        if isCompressed {
            guard let decompressed = lzfseDecompress(payload) else {
                throw VaultCryptoError.decompressionFailed
            }
            return decompressed
        }
        return payload
    }

    // MARK: Hashing

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: LZFSE

    /// LZFSE-compresses `data` and prefixes the 8-byte big-endian original length.
    /// Returns `nil` when compression is impossible.
    static func lzfseCompress(_ data: Data) -> Data? {
        var lengthBigEndian = UInt64(data.count).bigEndian
        var output = withUnsafeBytes(of: &lengthBigEndian) { Data($0) }
        guard !data.isEmpty else { return output }

        // LZFSE never expands meaningfully; start with headroom and grow if the encoder runs out.
        var capacity = data.count + 4096
        for _ in 0..<4 {
            var buffer = [UInt8](repeating: 0, count: capacity)
            let written = data.withUnsafeBytes { source -> Int in
                guard let sourceBase = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(
                    &buffer, capacity, sourceBase, data.count, nil, COMPRESSION_LZFSE)
            }
            if written > 0 {
                output.append(contentsOf: buffer[0..<written])
                return output
            }
            guard capacity <= maxUncompressedByteCount else { return nil }
            capacity *= 2
        }
        return nil
    }

    /// Reverses `lzfseCompress`, rejecting forged length prefixes above `maxUncompressedByteCount`.
    static func lzfseDecompress(_ data: Data) -> Data? {
        guard data.count >= 8 else { return nil }

        let encodedLength = data.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard encodedLength <= UInt64(maxUncompressedByteCount) else { return nil }
        let expectedCount = Int(encodedLength)
        guard expectedCount > 0 else { return Data() }

        let compressed = Data(data.dropFirst(8))
        guard !compressed.isEmpty else { return nil }

        var buffer = [UInt8](repeating: 0, count: expectedCount)
        let decoded = compressed.withUnsafeBytes { source -> Int in
            guard let sourceBase = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &buffer, expectedCount, sourceBase, compressed.count, nil, COMPRESSION_LZFSE)
        }
        guard decoded == expectedCount else { return nil }
        return Data(buffer[0..<decoded])
    }
}

private extension AES.GCM.SealedBox {
    /// `nonce ‖ ciphertext ‖ tag`; `combined` is optional in the API surface but always present here.
    var combinedData: Data {
        nonce.withUnsafeBytes { Data($0) } + ciphertext + tag
    }
}
