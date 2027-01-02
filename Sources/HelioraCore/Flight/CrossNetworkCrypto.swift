import CryptoKit
import Foundation
import Security

/// Connection path used to reach an approved peer.
public enum CoopTransportPath: String, Codable, CaseIterable, Sendable {
    case local
    case lanBonjour
    case lanDirect
    case tailscaleDirect
    case tailscaleRelayed
    case manualFallback

    public var label: String {
        switch self {
        case .local: return "Local"
        case .lanBonjour: return "LAN · Bonjour"
        case .lanDirect: return "LAN · Direct"
        case .tailscaleDirect: return "Tailscale direct"
        case .tailscaleRelayed: return "Tailscale relayed"
        case .manualFallback: return "Manual"
        }
    }
}

/// An approved peer stored locally in the user's allowlist.
public struct ApprovedPeer: Identifiable, Codable, Equatable, Sendable {
    public var id: String // Short grouped hex fingerprint of signing public key
    public var displayName: String
    public var signingPublicKey: Data
    public var agreementPublicKey: Data
    public var lastLANAddress: String?
    public var tailscaleAddress: String?
    public var port: UInt16
    public var lastPath: CoopTransportPath
    public var lastSeen: Date
    public var approvedAt: Date
    /// Permission chosen in Pair a Mac: Crew & Director, Demo Viewer, or Ask Each Time.
    public var permission: String?

    public init(
        id: String,
        displayName: String,
        signingPublicKey: Data,
        agreementPublicKey: Data,
        lastLANAddress: String? = nil,
        tailscaleAddress: String? = nil,
        port: UInt16 = 47820,
        lastPath: CoopTransportPath = .lanBonjour,
        lastSeen: Date = Date(),
        approvedAt: Date = Date(),
        permission: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.signingPublicKey = signingPublicKey
        self.agreementPublicKey = agreementPublicKey
        self.lastLANAddress = lastLANAddress
        self.tailscaleAddress = tailscaleAddress
        self.port = port
        self.lastPath = lastPath
        self.lastSeen = lastSeen
        self.approvedAt = approvedAt
        self.permission = permission
    }
}

/// Public identity material exchanged during pairing and session handshakes.
public struct PeerPublicIdentity: Codable, Equatable, Sendable {
    public var fingerprint: String
    public var displayName: String
    public var signingPublicKey: Data
    public var agreementPublicKey: Data

    public init(fingerprint: String, displayName: String, signingPublicKey: Data, agreementPublicKey: Data) {
        self.fingerprint = fingerprint
        self.displayName = displayName
        self.signingPublicKey = signingPublicKey
        self.agreementPublicKey = agreementPublicKey
    }
}

/// Long-term Curve25519 identity key pair stored in the macOS Keychain (non-syncing) or ephemerally for tests.
public struct PeerIdentity: Sendable {
    public let displayName: String
    public let signingPrivateKey: Curve25519.Signing.PrivateKey
    public let agreementPrivateKey: Curve25519.KeyAgreement.PrivateKey
    public let fingerprint: String

    public init(
        displayName: String = "ISV Meridian",
        signingPrivateKey: Curve25519.Signing.PrivateKey = Curve25519.Signing.PrivateKey(),
        agreementPrivateKey: Curve25519.KeyAgreement.PrivateKey = Curve25519.KeyAgreement.PrivateKey()
    ) {
        self.displayName = displayName
        self.signingPrivateKey = signingPrivateKey
        self.agreementPrivateKey = agreementPrivateKey
        self.fingerprint = Self.computeFingerprint(
            signingKey: signingPrivateKey.publicKey.rawRepresentation,
            agreementKey: agreementPrivateKey.publicKey.rawRepresentation
        )
    }

    public var publicIdentity: PeerPublicIdentity {
        PeerPublicIdentity(
            fingerprint: fingerprint,
            displayName: displayName,
            signingPublicKey: signingPrivateKey.publicKey.rawRepresentation,
            agreementPublicKey: agreementPrivateKey.publicKey.rawRepresentation
        )
    }

    /// Short grouped hex fingerprint (e.g. "7C2A · 91F0 · 4B6D").
    public static func computeFingerprint(signingKey: Data, agreementKey: Data) -> String {
        var data = Data()
        data.append(signingKey)
        data.append(agreementKey)
        let digest = SHA256.hash(data: data)
        let bytes = Array(digest.prefix(6))
        let hex = bytes.map { String(format: "%02X", $0) }.joined()
        let g1 = hex.prefix(4)
        let g2 = hex.dropFirst(4).prefix(4)
        let g3 = hex.dropFirst(8).prefix(4)
        return "\(g1) · \(g2) · \(g3)"
    }

    private static let keychainService = "com.heliora.app.coop.identity"
    private static let signingAccount = "signing-key-v1"
    private static let agreementAccount = "agreement-key-v1"

    /// Loads or creates the device's long-term identity in macOS Keychain (local-only, never synced).
    /// Falls back cleanly to an ephemeral identity if Keychain access is unavailable in headless environments.
    public static func loadOrCreateInKeychain(displayName: String = "ISV Meridian") -> PeerIdentity {
        if let signRaw = readKeychainItem(account: signingAccount),
           let agreeRaw = readKeychainItem(account: agreementAccount),
           let signKey = try? Curve25519.Signing.PrivateKey(rawRepresentation: signRaw),
           let agreeKey = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: agreeRaw) {
            return PeerIdentity(displayName: displayName, signingPrivateKey: signKey, agreementPrivateKey: agreeKey)
        }
        let created = PeerIdentity(displayName: displayName)
        _ = writeKeychainItem(account: signingAccount, data: created.signingPrivateKey.rawRepresentation)
        _ = writeKeychainItem(account: agreementAccount, data: created.agreementPrivateKey.rawRepresentation)
        return created
    }

    private static func readKeychainItem(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return data
    }

    @discardableResult
    private static func writeKeychainItem(account: String, data: Data) -> Bool {
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
}

/// File-backed long-term identity. Used instead of the login Keychain because an ad-hoc signed
/// build can make macOS ask for Keychain access, and that prompt must never appear.
public enum PeerIdentityFileStore {
    public struct Record: Codable {
        public var signingPrivateKey: Data
        public var agreementPrivateKey: Data
    }

    public static func defaultFileURL() -> URL {
        let base = ComputePreference.supportFolder
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("Heliora", isDirectory: true)
        return base.appendingPathComponent("Peers/identity.json")
    }

    public static func loadOrCreate(displayName: String, fileURL: URL = defaultFileURL()) -> PeerIdentity {
        if let data = try? Data(contentsOf: fileURL),
           let record = try? JSONDecoder().decode(Record.self, from: data),
           let signing = try? Curve25519.Signing.PrivateKey(rawRepresentation: record.signingPrivateKey),
           let agreement = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: record.agreementPrivateKey) {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return PeerIdentity(displayName: displayName, signingPrivateKey: signing, agreementPrivateKey: agreement)
        }
        let created = PeerIdentity(displayName: displayName)
        let record = Record(
            signingPrivateKey: created.signingPrivateKey.rawRepresentation,
            agreementPrivateKey: created.agreementPrivateKey.rawRepresentation
        )
        let folder = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
        return created
    }
}

/// Local-only allowlist of approved peers stored in Application Support (never synced, zero hardcoded peers).
public final class PeerAllowlistStore: @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL?
    private var peers: [String: ApprovedPeer] = [:]

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL { load(from: fileURL) }
    }

    public static func defaultStoreURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("Heliora/Peers/allowlist.json")
    }

    public func allPeers() -> [ApprovedPeer] {
        lock.lock(); defer { lock.unlock() }
        return peers.values.sorted { $0.lastSeen > $1.lastSeen }
    }

    public func peer(for fingerprint: String) -> ApprovedPeer? {
        lock.lock(); defer { lock.unlock() }
        return peers[fingerprint]
    }

    public func isApproved(fingerprint: String, signingPublicKey: Data) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let existing = peers[fingerprint] else { return false }
        return existing.signingPublicKey == signingPublicKey
    }

    public func approve(_ peer: ApprovedPeer) {
        lock.lock()
        peers[peer.id] = peer
        let snapshot = Array(peers.values)
        lock.unlock()
        save(snapshot)
    }

    @discardableResult
    public func revoke(fingerprint: String) -> Bool {
        lock.lock()
        let removed = peers.removeValue(forKey: fingerprint) != nil
        let snapshot = Array(peers.values)
        lock.unlock()
        if removed { save(snapshot) }
        return removed
    }

    public func updateConnection(fingerprint: String, path: CoopTransportPath, lanAddress: String? = nil, tailscaleAddress: String? = nil, port: UInt16? = nil) {
        lock.lock()
        guard var existing = peers[fingerprint] else { lock.unlock(); return }
        existing.lastPath = path
        existing.lastSeen = Date()
        if let lanAddress, !lanAddress.isEmpty { existing.lastLANAddress = lanAddress }
        if let tailscaleAddress, !tailscaleAddress.isEmpty { existing.tailscaleAddress = tailscaleAddress }
        if let port { existing.port = port }
        peers[fingerprint] = existing
        let snapshot = Array(peers.values)
        lock.unlock()
        save(snapshot)
    }

    private func load(from url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ApprovedPeer].self, from: data) else { return }
        lock.lock()
        peers = Dictionary(uniqueKeysWithValues: decoded.map { ($0.id, $0) })
        lock.unlock()
    }

    private func save(_ snapshot: [ApprovedPeer]) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal in headless or read-only environments.
        }
    }
}

/// Errors raised by pairing and encrypted session handshakes.
public enum CoopCryptoError: Error, Equatable, Sendable {
    case codeExpired
    case attemptsExceeded
    case invalidCode
    case unapprovedPeer
    case invalidSignature
    case replayOrOutOfOrder
    case authenticationFailed
    case malformedPacket
}

/// Verification symbols + 6-digit number derived from the pairing transcript so both users confirm no MITM.
public struct PairingVerification: Codable, Equatable, Sendable {
    public var symbols: [String]
    public var number: String

    public init(symbols: [String], number: String) {
        self.symbols = symbols
        self.number = number
    }

    public static let astronomyTable: [String] = [
        "Orbit", "Moon", "Star", "Comet",
        "Ring", "Nebula", "Pulsar", "Quasar",
        "Crater", "Aurora", "Eclipse", "Corona",
        "Zenith", "Nadir", "Solstice", "Equinox"
    ]

    public static func derive(from transcriptKey: SymmetricKey) -> PairingVerification {
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: transcriptKey,
            salt: Data("heliora-pairing-sas-v2".utf8),
            info: Data("verification".utf8),
            outputByteCount: 8
        )
        let bytes = derived.withUnsafeBytes { Array($0) }
        let symbols = (0..<4).map { astronomyTable[Int(bytes[$0]) % astronomyTable.count] }
        let n1 = Int(bytes[4]) % 100
        let n2 = Int(bytes[5]) % 100
        let n3 = Int(bytes[6]) % 100
        let number = String(format: "%02d %02d %02d", n1, n2, n3)
        return PairingVerification(symbols: symbols, number: number)
    }
}

/// Message sent during PAKE-style code pairing (the pairing code itself NEVER crosses the wire).
public struct PairingMessage: Codable, Equatable, Sendable {
    public var identity: PeerPublicIdentity
    public var ephemeralPublicKey: Data
    public var nonce: Data
    public var proofMAC: Data?

    public init(identity: PeerPublicIdentity, ephemeralPublicKey: Data, nonce: Data, proofMAC: Data? = nil) {
        self.identity = identity
        self.ephemeralPublicKey = ephemeralPublicKey
        self.nonce = nonce
        self.proofMAC = proofMAC
    }
}

/// 6-digit pairing code manager with 120-second expiry and max 5 attempts.
public struct PairingCodeSession: Sendable {
    public static let defaultTTL: TimeInterval = 120
    public static let maxAttempts: Int = 5

    public let code: String
    public let createdAt: Date
    public let expiresAt: Date
    public private(set) var attemptsUsed: Int = 0

    public init(code: String? = nil, now: Date = Date(), ttl: TimeInterval = defaultTTL) {
        if let code {
            self.code = code
        } else {
            let value = Int.random(in: 0..<1_000_000)
            self.code = String(format: "%06d", value)
        }
        self.createdAt = now
        self.expiresAt = now.addingTimeInterval(ttl)
    }

    public func secondsRemaining(at now: Date = Date()) -> Int {
        max(0, Int(expiresAt.timeIntervalSince(now).rounded(.up)))
    }

    public func isExpired(at now: Date = Date()) -> Bool {
        now >= expiresAt
    }

    public mutating func consumeAttempt(at now: Date = Date()) throws {
        guard !isExpired(at: now) else { throw CoopCryptoError.codeExpired }
        guard attemptsUsed < Self.maxAttempts else { throw CoopCryptoError.attemptsExceeded }
        attemptsUsed += 1
    }
}

/// PAKE-style mutual pairing handshake bound to a 6-digit code that never crosses the network.
public enum PairingHandshake {
    public struct Half: Sendable {
        public let identity: PeerIdentity
        public let ephemeralPrivateKey: Curve25519.KeyAgreement.PrivateKey
        public let nonce: Data

        public init(identity: PeerIdentity) {
            self.identity = identity
            self.ephemeralPrivateKey = Curve25519.KeyAgreement.PrivateKey()
            var rng = SystemRandomNumberGenerator()
            self.nonce = Data((0..<16).map { _ in UInt8.random(in: 0...255, using: &rng) })
        }

        public var helloMessage: PairingMessage {
            PairingMessage(
                identity: identity.publicIdentity,
                ephemeralPublicKey: ephemeralPrivateKey.publicKey.rawRepresentation,
                nonce: nonce
            )
        }
    }

    /// Derives the shared pairing key bound to both ephemeral keys, both identities, both nonces, and the secret code.
    public static func deriveTranscriptKey(
        local: Half,
        remote: PairingMessage,
        code: String,
        localIsHost: Bool
    ) throws -> SymmetricKey {
        let remoteEphemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: remote.ephemeralPublicKey)
        let shared = try local.ephemeralPrivateKey.sharedSecretFromKeyAgreement(with: remoteEphemeral)

        let hostMsg = localIsHost ? local.helloMessage : remote
        let joinMsg = localIsHost ? remote : local.helloMessage

        var transcript = Data("heliora-pake-v2|".utf8)
        transcript.append(Data(code.utf8))
        transcript.append(hostMsg.identity.signingPublicKey)
        transcript.append(hostMsg.identity.agreementPublicKey)
        transcript.append(hostMsg.ephemeralPublicKey)
        transcript.append(hostMsg.nonce)
        transcript.append(joinMsg.identity.signingPublicKey)
        transcript.append(joinMsg.identity.agreementPublicKey)
        transcript.append(joinMsg.ephemeralPublicKey)
        transcript.append(joinMsg.nonce)

        let salt = Data(SHA256.hash(data: transcript))
        return shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: Data("heliora-pairing-confirm".utf8),
            outputByteCount: 32
        )
    }

    public static func computeProof(key: SymmetricKey, role: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(role.utf8), using: key))
    }

    public static func verifyProof(_ proof: Data, key: SymmetricKey, role: String) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data(role.utf8), using: key)
    }
}

/// Signed ephemeral handshake message for mutually authenticated sessions between approved peers.
public struct SessionHandshakeMessage: Codable, Equatable, Sendable {
    public var protocolVersion: Int
    public var identity: PeerPublicIdentity
    public var ephemeralPublicKey: Data
    public var nonce: Data
    public var signature: Data

    public init(
        protocolVersion: Int = 2,
        identity: PeerPublicIdentity,
        ephemeralPublicKey: Data,
        nonce: Data,
        signature: Data
    ) {
        self.protocolVersion = protocolVersion
        self.identity = identity
        self.ephemeralPublicKey = ephemeralPublicKey
        self.nonce = nonce
        self.signature = signature
    }

    public static func signedPayload(protocolVersion: Int, fingerprint: String, ephemeralPublicKey: Data, nonce: Data) -> Data {
        var data = Data("heliora-session-v\(protocolVersion)|".utf8)
        data.append(Data(fingerprint.utf8))
        data.append(ephemeralPublicKey)
        data.append(nonce)
        return data
    }
}

/// ChaCha20-Poly1305 session cipher with separate directional keys and strictly monotonic nonces.
public final class EncryptedSessionCipher: @unchecked Sendable {
    private let lock = NSLock()
    private let sendKey: SymmetricKey
    private let recvKey: SymmetricKey
    private var sendCounter: UInt64 = 0
    private var expectedRecvCounter: UInt64 = 0
    public let remotePeerFingerprint: String

    public init(sendKey: SymmetricKey, recvKey: SymmetricKey, remotePeerFingerprint: String) {
        self.sendKey = sendKey
        self.recvKey = recvKey
        self.remotePeerFingerprint = remotePeerFingerprint
    }

    /// Creates a signed ephemeral handshake message for our side.
    public static func makeHandshake(identity: PeerIdentity, protocolVersion: Int = 2) throws -> (message: SessionHandshakeMessage, ephemeralPrivateKey: Curve25519.KeyAgreement.PrivateKey) {
        let eph = Curve25519.KeyAgreement.PrivateKey()
        var rng = SystemRandomNumberGenerator()
        let nonce = Data((0..<16).map { _ in UInt8.random(in: 0...255, using: &rng) })
        let payload = SessionHandshakeMessage.signedPayload(
            protocolVersion: protocolVersion,
            fingerprint: identity.fingerprint,
            ephemeralPublicKey: eph.publicKey.rawRepresentation,
            nonce: nonce
        )
        let sig = try identity.signingPrivateKey.signature(for: payload)
        let msg = SessionHandshakeMessage(
            protocolVersion: protocolVersion,
            identity: identity.publicIdentity,
            ephemeralPublicKey: eph.publicKey.rawRepresentation,
            nonce: nonce,
            signature: sig
        )
        return (msg, eph)
    }

    /// Verifies the peer's allowlist membership + Ed25519 signature and derives directional ChaCha20-Poly1305 keys.
    public static func establish(
        localIdentity: PeerIdentity,
        localMessage: SessionHandshakeMessage,
        localEphemeral: Curve25519.KeyAgreement.PrivateKey,
        remoteMessage: SessionHandshakeMessage,
        allowlist: PeerAllowlistStore,
        localIsInitiator: Bool
    ) throws -> EncryptedSessionCipher {
        let expectedFP = PeerIdentity.computeFingerprint(
            signingKey: remoteMessage.identity.signingPublicKey,
            agreementKey: remoteMessage.identity.agreementPublicKey
        )
        guard expectedFP == remoteMessage.identity.fingerprint,
              allowlist.isApproved(fingerprint: expectedFP, signingPublicKey: remoteMessage.identity.signingPublicKey) else {
            throw CoopCryptoError.unapprovedPeer
        }
        let remoteSignKey = try Curve25519.Signing.PublicKey(rawRepresentation: remoteMessage.identity.signingPublicKey)
        let remotePayload = SessionHandshakeMessage.signedPayload(
            protocolVersion: remoteMessage.protocolVersion,
            fingerprint: remoteMessage.identity.fingerprint,
            ephemeralPublicKey: remoteMessage.ephemeralPublicKey,
            nonce: remoteMessage.nonce
        )
        guard remoteSignKey.isValidSignature(remoteMessage.signature, for: remotePayload) else {
            throw CoopCryptoError.invalidSignature
        }

        let remoteEph = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: remoteMessage.ephemeralPublicKey)
        let shared = try localEphemeral.sharedSecretFromKeyAgreement(with: remoteEph)

        let initMsg = localIsInitiator ? localMessage : remoteMessage
        let respMsg = localIsInitiator ? remoteMessage : localMessage
        var saltData = Data("heliora-session-keys-v2|".utf8)
        saltData.append(initMsg.nonce)
        saltData.append(respMsg.nonce)
        saltData.append(initMsg.ephemeralPublicKey)
        saltData.append(respMsg.ephemeralPublicKey)
        let salt = Data(SHA256.hash(data: saltData))

        let initToResp = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: Data("i2r".utf8),
            outputByteCount: 32
        )
        let respToInit = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: Data("r2i".utf8),
            outputByteCount: 32
        )
        return EncryptedSessionCipher(
            sendKey: localIsInitiator ? initToResp : respToInit,
            recvKey: localIsInitiator ? respToInit : initToResp,
            remotePeerFingerprint: expectedFP
        )
    }

    private static func makeNonce(counter: UInt64) throws -> ChaChaPoly.Nonce {
        var bytes = Data(count: 12)
        var be = counter.bigEndian
        withUnsafeBytes(of: &be) { raw in
            bytes.replaceSubrange(4..<12, with: raw)
        }
        return try ChaChaPoly.Nonce(data: bytes)
    }

    /// Seals plaintext with a strictly monotonic counter prefix [8-byte BE counter][ciphertext][16-byte tag].
    public func seal(_ plaintext: Data) throws -> Data {
        lock.lock()
        let counter = sendCounter
        sendCounter &+= 1
        lock.unlock()

        let nonce = try Self.makeNonce(counter: counter)
        var counterData = Data(count: 8)
        var be = counter.bigEndian
        withUnsafeBytes(of: &be) { counterData.replaceSubrange(0..<8, with: $0) }

        let sealed = try ChaChaPoly.seal(plaintext, using: sendKey, nonce: nonce, authenticating: counterData)
        var packet = Data()
        packet.reserveCapacity(8 + sealed.ciphertext.count + 16)
        packet.append(counterData)
        packet.append(sealed.ciphertext)
        packet.append(sealed.tag)
        return packet
    }

    /// Opens a sealed packet, rejecting tampered, replayed, or out-of-order packets.
    public func open(_ packet: Data) throws -> Data {
        guard packet.count >= 8 + 16 else { throw CoopCryptoError.malformedPacket }
        let counterData = packet.prefix(8)
        let counter = counterData.withUnsafeBytes { $0.load(as: UInt64.self).bigEndian }

        lock.lock()
        guard counter == expectedRecvCounter else {
            lock.unlock()
            throw CoopCryptoError.replayOrOutOfOrder
        }
        lock.unlock()

        let nonce = try Self.makeNonce(counter: counter)
        let ciphertext = packet.subdata(in: 8..<(packet.count - 16))
        let tag = packet.suffix(16)
        let box = try ChaChaPoly.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        do {
            let plaintext = try ChaChaPoly.open(box, using: recvKey, authenticating: counterData)
            lock.lock()
            expectedRecvCounter &+= 1
            lock.unlock()
            return plaintext
        } catch {
            throw CoopCryptoError.authenticationFailed
        }
    }
}
