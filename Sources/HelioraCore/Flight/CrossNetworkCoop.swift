import Foundation
import Network

/// Protocol versions supported by Heliora Co-Op.
public enum CoopProtocolVersion: Int, Codable, Sendable {
    case v1LegacyLAN = 1
    case v2Encrypted = 2
}

/// Message kinds carried inside a Protocol v2 CoopEnvelope.
public enum CoopMessageKind: String, Codable, Sendable {
    case hello
    case pairRequest
    case pairConfirm
    case roster
    case roleRequest
    case roleGrant
    case stateSnapshot
    case inputEvent
    case directorCue
    case expeditionCue
    case challengeState
    case ping
    case pong
    case resync
    case bye
}

/// Shared Demo Director cue broadcast from Director (host) to connected Macs.
public struct SharedDirectorCue: Codable, Equatable, Sendable {
    public var preset: DemoDirectorPreset
    public var startSimulationTime: Double
    public var isPaused: Bool
    public var stepIndex: Int
    public var resetCount: Int
    public var followDirectorCamera: Bool

    public init(
        preset: DemoDirectorPreset,
        startSimulationTime: Double,
        isPaused: Bool = false,
        stepIndex: Int = 0,
        resetCount: Int = 0,
        followDirectorCamera: Bool = false
    ) {
        self.preset = preset
        self.startSimulationTime = startSimulationTime
        self.isPaused = isPaused
        self.stepIndex = stepIndex
        self.resetCount = resetCount
        self.followDirectorCamera = followDirectorCamera
    }
}

/// Shared Co-Op Challenge sync payload.
public struct CoopChallengeSyncPayload: Codable, Equatable, Sendable {
    public var challengeID: String
    public var progress: Double
    public var completedSteps: [String]
    public var elapsedSeconds: Double
    public var isCompleted: Bool

    public init(challengeID: String, progress: Double, completedSteps: [String], elapsedSeconds: Double, isCompleted: Bool) {
        self.challengeID = challengeID
        self.progress = progress
        self.completedSteps = completedSteps
        self.elapsedSeconds = elapsedSeconds
        self.isCompleted = isCompleted
    }
}

/// Ping/pong timestamp payload for RTT and clock-offset estimation.
public struct CoopPingPayload: Codable, Equatable, Sendable {
    public var sequence: UInt64
    public var sentAtMs: Double
    public var hostSimTime: Double?

    public init(sequence: UInt64, sentAtMs: Double, hostSimTime: Double? = nil) {
        self.sequence = sequence
        self.sentAtMs = sentAtMs
        self.hostSimTime = hostSimTime
    }
}

/// Protocol v2 wire envelope (strictly bounded to 64 KiB, sorted-keys JSON).
public struct CoopEnvelope: Codable, Equatable, Sendable {
    public static let maxPacketBytes = 65_536

    public var version: CoopProtocolVersion
    public var kind: CoopMessageKind
    public var senderFingerprint: String
    public var sessionID: String
    public var sequence: UInt64
    public var syncFrame: CoopSyncFrame?
    public var directorCue: SharedDirectorCue?
    public var expeditionCue: ExpeditionSyncCue?
    public var challengeState: CoopChallengeSyncPayload?
    public var ping: CoopPingPayload?
    public var requestedRole: CoopRole?
    public var statusNote: String?

    public init(
        version: CoopProtocolVersion = .v2Encrypted,
        kind: CoopMessageKind,
        senderFingerprint: String,
        sessionID: String,
        sequence: UInt64 = 0,
        syncFrame: CoopSyncFrame? = nil,
        directorCue: SharedDirectorCue? = nil,
        expeditionCue: ExpeditionSyncCue? = nil,
        challengeState: CoopChallengeSyncPayload? = nil,
        ping: CoopPingPayload? = nil,
        requestedRole: CoopRole? = nil,
        statusNote: String? = nil
    ) {
        self.version = version
        self.kind = kind
        self.senderFingerprint = senderFingerprint
        self.sessionID = sessionID
        self.sequence = sequence
        self.syncFrame = syncFrame
        self.directorCue = directorCue
        self.expeditionCue = expeditionCue
        self.challengeState = challengeState
        self.ping = ping
        self.requestedRole = requestedRole
        self.statusNote = statusNote
    }

    public func encodeWire() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maxPacketBytes else { throw CoopCryptoError.malformedPacket }
        return data
    }

    public static func decodeWire(_ data: Data) throws -> CoopEnvelope {
        guard !data.isEmpty, data.count <= Self.maxPacketBytes else { throw CoopCryptoError.malformedPacket }
        let env = try JSONDecoder().decode(CoopEnvelope.self, from: data)
        guard env.version == .v2Encrypted || env.version == .v1LegacyLAN else {
            throw CoopCryptoError.malformedPacket
        }
        return env
    }
}

/// Ordered address fallback candidate tried sequentially (LAN first, then last LAN address, then Tailscale).
public struct FallbackCandidate: Equatable, Sendable {
    public var path: CoopTransportPath
    public var host: String
    public var port: UInt16
    public var timeoutSeconds: TimeInterval

    public init(path: CoopTransportPath, host: String, port: UInt16, timeoutSeconds: TimeInterval) {
        self.path = path
        self.host = host
        self.port = port
        self.timeoutSeconds = timeoutSeconds
    }
}

/// Outcome of one step in the ordered fallback chain.
public struct FallbackAttemptResult: Equatable, Sendable {
    public var candidate: FallbackCandidate
    public var succeeded: Bool
    public var detail: String

    public init(candidate: FallbackCandidate, succeeded: Bool, detail: String) {
        self.candidate = candidate
        self.succeeded = succeeded
        self.detail = detail
    }
}

/// Strictly sequential ordered fallback resolver: LAN Bonjour (3s) -> last LAN address (2s) -> Tailscale (5s) -> Manual.
public enum OrderedFallbackResolver {
    public static let defaultPort: UInt16 = 47820

    public static func buildCandidates(
        bonjourHost: String? = nil,
        lastLANAddress: String? = nil,
        tailscaleAddress: String? = nil,
        port: UInt16 = defaultPort,
        lanOnlyMode: Bool = false
    ) -> [FallbackCandidate] {
        var list: [FallbackCandidate] = []
        if let bonjourHost, !bonjourHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(FallbackCandidate(path: .lanBonjour, host: bonjourHost.trimmingCharacters(in: .whitespacesAndNewlines), port: port, timeoutSeconds: 3.0))
        }
        if let lastLANAddress, !lastLANAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(FallbackCandidate(path: .lanDirect, host: lastLANAddress.trimmingCharacters(in: .whitespacesAndNewlines), port: port, timeoutSeconds: 2.0))
        }
        if !lanOnlyMode, let tailscaleAddress, !tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(FallbackCandidate(path: .tailscaleDirect, host: tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines), port: port, timeoutSeconds: 5.0))
        }
        return list
    }

    /// Runs candidates strictly in order and stops at the first success.
    public static func resolve(
        candidates: [FallbackCandidate],
        attempt: (FallbackCandidate) async -> (Bool, String)
    ) async -> (connected: FallbackCandidate?, attempts: [FallbackAttemptResult]) {
        var attempts: [FallbackAttemptResult] = []
        for candidate in candidates {
            let (ok, detail) = await attempt(candidate)
            attempts.append(FallbackAttemptResult(candidate: candidate, succeeded: ok, detail: detail))
            if ok {
                return (candidate, attempts)
            }
        }
        return (nil, attempts)
    }

    /// Real TCP socket reachability probe using Network.framework with an enforced deadline timeout.
    public static func probeTCP(host: String, port: UInt16, timeoutSeconds: TimeInterval) async -> (Bool, String) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return (false, "invalid-port")
        }
        return await withCheckedContinuation { cont in
            let q = DispatchQueue(label: "heliora.coop.probe.\(UUID().uuidString)", qos: .userInitiated)
            let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            final class Once: @unchecked Sendable {
                private let lock = NSLock()
                private var done = false
                func finish(_ block: () -> Void) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !done else { return }
                    done = true
                    block()
                }
            }
            let once = Once()
            let timer = DispatchWorkItem {
                once.finish {
                    conn.cancel()
                    cont.resume(returning: (false, "timeout"))
                }
            }
            q.asyncAfter(deadline: .now() + max(timeoutSeconds, 0.05), execute: timer)
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    once.finish {
                        timer.cancel()
                        conn.cancel()
                        cont.resume(returning: (true, "connected"))
                    }
                case .failed(let err):
                    once.finish {
                        timer.cancel()
                        conn.cancel()
                        cont.resume(returning: (false, "failed:\(err.localizedDescription)"))
                    }
                case .waiting(let err):
                    // Immediate connection-refused on loopback/LAN reports .waiting(.posix(.ECONNREFUSED))
                    if case .posix(let code) = err, code == .ECONNREFUSED || code == .EHOSTUNREACH || code == .ENETUNREACH {
                        once.finish {
                            timer.cancel()
                            conn.cancel()
                            cont.resume(returning: (false, "refused:\(code)"))
                        }
                    }
                default:
                    break
                }
            }
            conn.start(queue: q)
        }
    }

    /// Runs candidates strictly in order using real TCP socket probes with each candidate's timeout.
    public static func resolveTCP(
        candidates: [FallbackCandidate]
    ) async -> (connected: FallbackCandidate?, attempts: [FallbackAttemptResult]) {
        await resolve(candidates: candidates) { candidate in
            await probeTCP(host: candidate.host, port: candidate.port, timeoutSeconds: candidate.timeoutSeconds)
        }
    }

    /// Classifies a Tailscale connection as direct or relayed based on measured RTT heuristic (> 95 ms suggests DERP relay).
    public static func classifyTailscalePath(rttMs: Double) -> CoopTransportPath {
        rttMs > 95.0 ? .tailscaleRelayed : .tailscaleDirect
    }
}

/// Link health shown in the Co-Op HUD.
public enum CoopLinkHealth: Equatable, Sendable {
    case synced
    case weakLink
    case reconnecting(secondsRemaining: Int)
    case soloOffline

    public var label: String {
        switch self {
        case .synced: return "Synced"
        case .weakLink: return "Weak link"
        case .reconnecting(let s): return "Reconnecting… \(s) s"
        case .soloOffline: return "Solo Offline"
        }
    }
}

/// Remote ship snapshot used for smooth 100 ms buffered interpolation and bounded 250 ms extrapolation.
public struct RemoteShipSnapshot: Equatable, Sendable {
    public var timestamp: Double
    public var position: Vec3
    public var velocity: Vec3
    public var throttle: Double

    public init(timestamp: Double, position: Vec3, velocity: Vec3, throttle: Double) {
        self.timestamp = timestamp
        self.position = position
        self.velocity = velocity
        self.throttle = throttle
    }
}

/// Smoothly interpolates remote ships (~100 ms behind latest snapshot) with bounded 250 ms extrapolation and RTT/offset tracking.
public struct RemoteShipInterpolator: Sendable {
    public static let interpolationDelaySeconds: Double = 0.10
    public static let maxExtrapolationSeconds: Double = 0.25

    private var snapshots: [RemoteShipSnapshot] = []
    private var rttSamplesMs: [Double] = []
    private var clockOffsetSamplesSec: [Double] = []

    public init() {}

    public mutating func push(_ snapshot: RemoteShipSnapshot) {
        if let last = snapshots.last, snapshot.timestamp < last.timestamp {
            return
        }
        snapshots.append(snapshot)
        if snapshots.count > 16 {
            snapshots.removeFirst(snapshots.count - 16)
        }
    }

    public mutating func recordRTT(rttMs: Double, clockOffsetSec: Double = 0) {
        rttSamplesMs.append(max(0, rttMs))
        if rttSamplesMs.count > 8 { rttSamplesMs.removeFirst() }
        clockOffsetSamplesSec.append(clockOffsetSec)
        if clockOffsetSamplesSec.count > 8 { clockOffsetSamplesSec.removeFirst() }
    }

    /// Median RTT of the last 8 samples.
    public var medianRTTMs: Double {
        Self.median(rttSamplesMs)
    }

    /// Median clock offset of the last 8 samples.
    public var medianClockOffsetSec: Double {
        Self.median(clockOffsetSamplesSec)
    }

    /// Jitter estimate over recent RTT samples.
    public var jitterMs: Double {
        guard let lo = rttSamplesMs.min(), let hi = rttSamplesMs.max(), rttSamplesMs.count >= 2 else { return 0 }
        return (hi - lo) * 0.5
    }

    /// Adaptive snapshot send rate: 20 Hz normally, 10 Hz above 150 ms RTT.
    public var recommendedSendRateHz: Double {
        medianRTTMs > 150.0 ? 10.0 : 20.0
    }

    /// Samples interpolated or bounded-extrapolated state at renderTime (typically now - 0.10).
    public func sample(at renderTime: Double) -> (position: Vec3, velocity: Vec3, throttle: Double, isStale: Bool)? {
        guard let first = snapshots.first, let last = snapshots.last else { return nil }
        if renderTime <= first.timestamp {
            return (first.position, first.velocity, first.throttle, false)
        }
        if renderTime <= last.timestamp {
            for i in 0..<(snapshots.count - 1) {
                let a = snapshots[i], b = snapshots[i + 1]
                if renderTime >= a.timestamp && renderTime <= b.timestamp {
                    let span = max(b.timestamp - a.timestamp, 1e-6)
                    let t = (renderTime - a.timestamp) / span
                    let pos = a.position + (b.position - a.position) * t
                    let vel = a.velocity + (b.velocity - a.velocity) * t
                    let thr = a.throttle + (b.throttle - a.throttle) * t
                    return (pos, vel, thr, false)
                }
            }
            return (last.position, last.velocity, last.throttle, false)
        }
        let dt = renderTime - last.timestamp
        if dt <= Self.maxExtrapolationSeconds {
            let pos = last.position + last.velocity * dt
            return (pos, last.velocity, last.throttle, false)
        }
        let clampedPos = last.position + last.velocity * Self.maxExtrapolationSeconds
        return (clampedPos, last.velocity, last.throttle, true)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) * 0.5
    }
}

/// Reconnect state machine: keeps local flight running and retries ordered fallback for 30 seconds.
public struct ReconnectStateMachine: Sendable {
    public static let retryWindowSeconds: Double = 30.0

    public private(set) var health: CoopLinkHealth = .soloOffline
    public private(set) var retryStartedAt: Date?
    public private(set) var reconnectAttempts: Int = 0
    public private(set) var needsResync: Bool = false

    public init() {}

    public mutating func markSynced() {
        health = .synced
        retryStartedAt = nil
        reconnectAttempts = 0
    }

    public mutating func markWeakLink() {
        health = .weakLink
    }

    public mutating func onConnectionDropped(at now: Date = Date()) {
        retryStartedAt = now
        reconnectAttempts = 1
        health = .reconnecting(secondsRemaining: Int(Self.retryWindowSeconds))
    }

    public mutating func tick(at now: Date = Date()) -> Bool {
        guard let started = retryStartedAt else { return false }
        let elapsed = now.timeIntervalSince(started)
        let remaining = Self.retryWindowSeconds - elapsed
        if remaining <= 0 {
            retryStartedAt = nil
            health = .soloOffline
            return false
        }
        reconnectAttempts += 1
        health = .reconnecting(secondsRemaining: max(1, Int(remaining.rounded(.up))))
        return true
    }

    public mutating func onReconnected() {
        retryStartedAt = nil
        health = .synced
        needsResync = true
    }

    public mutating func clearResyncFlag() {
        needsResync = false
    }

    public mutating func continueSoloOffline() {
        retryStartedAt = nil
        reconnectAttempts = 0
        needsResync = false
        health = .soloOffline
    }
}

/// Settings for cross-network Co-Op (no hardcoded hosts or IPs).
public struct CrossNetworkCoopSettings: Codable, Equatable, Sendable {
    public var listenPort: UInt16 = OrderedFallbackResolver.defaultPort
    public var askBeforePairedPeerJoins: Bool = true
    public var allowLegacyLANPeers: Bool = false
    public var lanOnlyMode: Bool = false
    public var followDirectorCamera: Bool = false

    public init() {}
}

/// Native Network.framework + CryptoKit cross-network Co-Op transport.
/// Supports loopback-only binding for tests, approved-peer mutual auth, ChaCha20-Poly1305 encryption,
/// PAKE-style code pairing, and Shared Demo Director cues.
public final class CrossNetworkCoopTransport: @unchecked Sendable {
    private enum FrameType: UInt8 {
        case pairHello = 1
        case pairProof = 2
        case sessionHandshake = 3
        case encryptedEnvelope = 4
        case reject = 5
    }

    private let queue = DispatchQueue(label: "heliora.crossnet.coop.transport", qos: .utility)
    public let identity: PeerIdentity
    public let allowlist: PeerAllowlistStore
    /// When false, an incoming pairing stays pending until the host presses Allow.
    public var approvesIncomingPairingAutomatically = true
    public var settings: CrossNetworkCoopSettings

    private var listener: NWListener?
    private var activeConnections: [String: (NWConnection, EncryptedSessionCipher)] = [:]
    private var pendingConnections: [NWConnection] = []
    private var activePairingCode: PairingCodeSession?

    public var onEnvelopeReceived: ((CoopEnvelope, String) -> Void)?
    public var onPeerConnected: ((PeerPublicIdentity, CoopTransportPath) -> Void)?
    public var onPeerRejected: ((String) -> Void)?
    public var onPeerPaired: ((ApprovedPeer, PairingVerification) -> Void)?
    public var onListenerReady: ((UInt16) -> Void)?

    public init(identity: PeerIdentity, allowlist: PeerAllowlistStore, settings: CrossNetworkCoopSettings = CrossNetworkCoopSettings()) {
        self.identity = identity
        self.allowlist = allowlist
        self.settings = settings
    }

    /// Starts a pairing window with a 6-digit code (120 s TTL, 5 attempts).
    @discardableResult
    public func beginPairingWindow(code: String? = nil) -> PairingCodeSession {
        let session = PairingCodeSession(code: code)
        queue.sync { self.activePairingCode = session }
        return session
    }

    /// Starts listening on the configured TCP port. Pass bindLoopbackOnly true for loopback-only tests.
    public func startListening(port: UInt16? = nil, bindLoopbackOnly: Bool = false, advertiseBonjour: Bool = false, sessionName: String = "Heliora") throws {
        stop()
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let targetPort = port ?? settings.listenPort
        if bindLoopbackOnly {
            let nwPort: NWEndpoint.Port = targetPort == 0 ? .any : (NWEndpoint.Port(rawValue: targetPort) ?? .any)
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
        }
        let newListener: NWListener
        if !bindLoopbackOnly, targetPort != 0, let nwPort = NWEndpoint.Port(rawValue: targetPort) {
            newListener = try NWListener(using: params, on: nwPort)
        } else {
            newListener = try NWListener(using: params)
        }
        if advertiseBonjour {
            newListener.service = NWListener.Service(name: sessionName, type: CoopFlightDeckState.bonjourServiceType)
        }
        newListener.stateUpdateHandler = { [weak self] state in
            if case .ready = state, let actualPort = newListener.port?.rawValue {
                self?.onListenerReady?(actualPort)
            }
        }
        newListener.newConnectionHandler = { [weak self] conn in
            self?.handleIncoming(conn)
        }
        newListener.start(queue: queue)
        listener = newListener
    }


    /// Remote address of a live connection, used to remember a peer's last LAN address.
    static func remoteHostString(of conn: NWConnection) -> String? {
        let endpoint = conn.currentPath?.remoteEndpoint ?? conn.endpoint
        guard case .hostPort(let host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let address):
            return "\(address)".split(separator: "%").first.map(String.init)
        case .ipv6(let address):
            let text = "\(address)".split(separator: "%").first.map(String.init) ?? "\(address)"
            return text
        case .name(let name, _):
            return name
        @unknown default:
            return nil
        }
    }

    static func isLANHost(_ host: String) -> Bool {
        let value = host.lowercased()
        if value == "localhost" || value.hasSuffix(".local") || value == "::1" { return true }
        if value.hasPrefix("10.") || value.hasPrefix("192.168.") || value.hasPrefix("127.") || value.hasPrefix("169.254.") { return true }
        if value.hasPrefix("172.") {
            let parts = value.split(separator: ".")
            if parts.count == 4, let second = Int(parts[1]), (16...31).contains(second) { return true }
        }
        return false
    }

    /// Connects to a host to pair using a 6-digit code (code never crosses the wire).
    public func pairWithHost(host: String, port: UInt16, code: String, autoApprove: Bool = true, completion: @escaping @Sendable (Result<(ApprovedPeer, PairingVerification), Error>) -> Void) {
        let nwHost = NWEndpoint.Host(host)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            completion(.failure(CoopCryptoError.malformedPacket))
            return
        }
        let conn = NWConnection(host: nwHost, port: nwPort, using: .tcp)
        let localHalf = PairingHandshake.Half(identity: identity)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let helloBytes = try? encoder.encode(localHalf.helloMessage) else {
                    conn.cancel(); completion(.failure(CoopCryptoError.malformedPacket)); return
                }
                Self.sendRawFrame(type: .pairHello, payload: helloBytes, on: conn)
                Self.receiveRawFrame(on: conn) { result in
                    switch result {
                    case .failure(let err):
                        conn.cancel(); completion(.failure(err))
                    case .success(let (frameType, body)):
                        guard frameType == .pairHello, let hostHello = try? decoder.decode(PairingMessage.self, from: body) else {
                            conn.cancel(); completion(.failure(CoopCryptoError.invalidCode)); return
                        }
                        do {
                            let key = try PairingHandshake.deriveTranscriptKey(local: localHalf, remote: hostHello, code: code, localIsHost: false)
                            let joinProof = PairingHandshake.computeProof(key: key, role: "joiner")
                            let proofMsg = PairingMessage(identity: self.identity.publicIdentity, ephemeralPublicKey: localHalf.ephemeralPrivateKey.publicKey.rawRepresentation, nonce: localHalf.nonce, proofMAC: joinProof)
                            let proofBytes = try encoder.encode(proofMsg)
                            Self.sendRawFrame(type: .pairProof, payload: proofBytes, on: conn)
                            Self.receiveRawFrame(on: conn) { resp in
                                defer { conn.cancel() }
                                switch resp {
                                case .failure(let err):
                                    completion(.failure(err))
                                case .success(let (respType, respBody)):
                                    guard respType == .pairProof,
                                          let hostProofMsg = try? decoder.decode(PairingMessage.self, from: respBody),
                                          let hostProof = hostProofMsg.proofMAC,
                                          PairingHandshake.verifyProof(hostProof, key: key, role: "host") else {
                                        completion(.failure(CoopCryptoError.invalidCode)); return
                                    }
                                    let sas = PairingVerification.derive(from: key)
                                    let dialedLAN = Self.isLANHost(host)
                                    let peer = ApprovedPeer(
                                        id: hostHello.identity.fingerprint,
                                        displayName: hostHello.identity.displayName,
                                        signingPublicKey: hostHello.identity.signingPublicKey,
                                        agreementPublicKey: hostHello.identity.agreementPublicKey,
                                        lastLANAddress: dialedLAN ? host : nil,
                                        tailscaleAddress: dialedLAN ? nil : host,
                                        port: port,
                                        lastPath: dialedLAN ? .lanDirect : .tailscaleDirect
                                    )
                                    if autoApprove { self.allowlist.approve(peer) }
                                    self.onPeerPaired?(peer, sas)
                                    completion(.success((peer, sas)))
                                }
                            }
                        } catch {
                            conn.cancel(); completion(.failure(error))
                        }
                    }
                }
            case .failed(let err):
                conn.cancel()
                completion(.failure(err))
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    /// Connects to an already-approved host with mutual Ed25519+X25519 authentication and ChaCha20-Poly1305 encryption.
    public func connectToApprovedHost(host: String, port: UInt16, path: CoopTransportPath = .tailscaleDirect, completion: @escaping @Sendable (Result<String, Error>) -> Void) {
        let nwHost = NWEndpoint.Host(host)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            completion(.failure(CoopCryptoError.malformedPacket))
            return
        }
        let conn = NWConnection(host: nwHost, port: nwPort, using: .tcp)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                do {
                    let (localMsg, localEph) = try EncryptedSessionCipher.makeHandshake(identity: self.identity)
                    let bytes = try encoder.encode(localMsg)
                    Self.sendRawFrame(type: .sessionHandshake, payload: bytes, on: conn)
                    Self.receiveRawFrame(on: conn) { result in
                        switch result {
                        case .failure(let err):
                            conn.cancel(); completion(.failure(err))
                        case .success(let (frameType, body)):
                            guard frameType == .sessionHandshake,
                                  let remoteMsg = try? decoder.decode(SessionHandshakeMessage.self, from: body) else {
                                conn.cancel(); completion(.failure(CoopCryptoError.unapprovedPeer)); return
                            }
                            do {
                                let cipher = try EncryptedSessionCipher.establish(
                                    localIdentity: self.identity,
                                    localMessage: localMsg,
                                    localEphemeral: localEph,
                                    remoteMessage: remoteMsg,
                                    allowlist: self.allowlist,
                                    localIsInitiator: true
                                )
                                self.activeConnections[cipher.remotePeerFingerprint] = (conn, cipher)
                                let remote = Self.remoteHostString(of: conn)
                                self.allowlist.updateConnection(
                                    fingerprint: cipher.remotePeerFingerprint,
                                    path: path,
                                    lanAddress: remote.flatMap { Self.isLANHost($0) ? $0 : nil },
                                    tailscaleAddress: (remote != nil && !Self.isLANHost(remote!)) ? remote : nil
                                )
                                self.onPeerConnected?(remoteMsg.identity, path)
                                self.receiveEncryptedLoop(on: conn, cipher: cipher)
                                completion(.success(cipher.remotePeerFingerprint))
                            } catch {
                                conn.cancel(); completion(.failure(error))
                            }
                        }
                    }
                } catch {
                    conn.cancel(); completion(.failure(error))
                }
            case .failed(let err):
                conn.cancel(); completion(.failure(err))
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    /// Sends an encrypted CoopEnvelope to all authenticated peers (or one specific peer).
    public func send(_ envelope: CoopEnvelope, to peerFingerprint: String? = nil) {
        guard let wire = try? envelope.encodeWire() else { return }
        queue.async { [weak self] in
            guard let self else { return }
            for (fp, entry) in self.activeConnections {
                if let peerFingerprint, fp != peerFingerprint { continue }
                if let sealed = try? entry.1.seal(wire) {
                    Self.sendRawFrame(type: .encryptedEnvelope, payload: sealed, on: entry.0)
                }
            }
        }
    }

    /// Number of currently live authenticated peer connections.
    public var activeConnectionCount: Int {
        queue.sync { activeConnections.count }
    }

    /// Revokes a peer and immediately terminates any active connection with it.
    public func revokeAndDisconnect(fingerprint: String) {
        _ = allowlist.revoke(fingerprint: fingerprint)
        queue.sync {
            if let entry = self.activeConnections.removeValue(forKey: fingerprint) {
                entry.0.cancel()
            }
        }
    }

    public func stop() {
        queue.sync {
            self.listener?.cancel()
            self.listener = nil
            for (_, entry) in self.activeConnections { entry.0.cancel() }
            self.activeConnections.removeAll()
            for conn in self.pendingConnections { conn.cancel() }
            self.pendingConnections.removeAll()
        }
    }

    private func handleIncoming(_ conn: NWConnection) {
        pendingConnections.append(conn)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .ready = state {
                Self.receiveRawFrame(on: conn) { result in
                    switch result {
                    case .failure:
                        conn.cancel()
                    case .success(let (frameType, body)):
                        switch frameType {
                        case .pairHello:
                            self.handleIncomingPairing(joinHelloBytes: body, on: conn)
                        case .sessionHandshake:
                            self.handleIncomingSession(remoteBytes: body, on: conn)
                        default:
                            Self.sendRawFrame(type: .reject, payload: Data("unexpected".utf8), on: conn)
                            conn.cancel()
                        }
                    }
                }
            }
        }
        conn.start(queue: queue)
    }

    private func handleIncomingPairing(joinHelloBytes: Data, on conn: NWConnection) {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        guard var codeSession = activePairingCode,
              let joinHello = try? decoder.decode(PairingMessage.self, from: joinHelloBytes) else {
            Self.sendRawFrame(type: .reject, payload: Data("no-pairing-window".utf8), on: conn)
            conn.cancel()
            return
        }
        do {
            try codeSession.consumeAttempt()
            activePairingCode = codeSession
        } catch {
            Self.sendRawFrame(type: .reject, payload: Data("code-expired-or-locked".utf8), on: conn)
            conn.cancel()
            return
        }
        let localHalf = PairingHandshake.Half(identity: identity)
        guard let hostHelloBytes = try? encoder.encode(localHalf.helloMessage) else {
            conn.cancel(); return
        }
        Self.sendRawFrame(type: .pairHello, payload: hostHelloBytes, on: conn)
        let pairingCodeSnapshot = codeSession.code
        Self.receiveRawFrame(on: conn) { [weak self] result in
            guard let self else { conn.cancel(); return }
            switch result {
            case .failure:
                conn.cancel()
                return
            case .success(let (frameType, body)):
                guard frameType == .pairProof,
                      let joinProofMsg = try? decoder.decode(PairingMessage.self, from: body),
                      let joinProof = joinProofMsg.proofMAC else {
                    Self.sendRawFrame(type: .reject, payload: Data("bad-proof".utf8), on: conn, cancelAfter: true)
                    return
                }
                do {
                    let key = try PairingHandshake.deriveTranscriptKey(local: localHalf, remote: joinHello, code: pairingCodeSnapshot, localIsHost: true)
                    guard PairingHandshake.verifyProof(joinProof, key: key, role: "joiner") else {
                        Self.sendRawFrame(type: .reject, payload: Data("invalid-code".utf8), on: conn, cancelAfter: true)
                        self.onPeerRejected?("invalid-pairing-code")
                        return
                    }
                    let hostProof = PairingHandshake.computeProof(key: key, role: "host")
                    let hostProofMsg = PairingMessage(identity: self.identity.publicIdentity, ephemeralPublicKey: localHalf.ephemeralPrivateKey.publicKey.rawRepresentation, nonce: localHalf.nonce, proofMAC: hostProof)
                    let hostProofBytes = try encoder.encode(hostProofMsg)
                    let sas = PairingVerification.derive(from: key)
                    let remote = Self.remoteHostString(of: conn)
                    let remoteLAN = remote.flatMap { Self.isLANHost($0) ? $0 : nil }
                    let peer = ApprovedPeer(
                        id: joinHello.identity.fingerprint,
                        displayName: joinHello.identity.displayName,
                        signingPublicKey: joinHello.identity.signingPublicKey,
                        agreementPublicKey: joinHello.identity.agreementPublicKey,
                        lastLANAddress: remoteLAN,
                        tailscaleAddress: (remote != nil && remoteLAN == nil) ? remote : nil,
                        lastPath: remoteLAN == nil ? .tailscaleDirect : .lanDirect
                    )
                    if self.approvesIncomingPairingAutomatically { self.allowlist.approve(peer) }
                    self.onPeerPaired?(peer, sas)
                    Self.sendRawFrame(type: .pairProof, payload: hostProofBytes, on: conn, cancelAfter: true)
                } catch {
                    Self.sendRawFrame(type: .reject, payload: Data("pairing-error".utf8), on: conn, cancelAfter: true)
                }
            }
        }
    }

    private func handleIncomingSession(remoteBytes: Data, on conn: NWConnection) {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        guard let remoteMsg = try? decoder.decode(SessionHandshakeMessage.self, from: remoteBytes) else {
            Self.sendRawFrame(type: .reject, payload: Data("bad-handshake".utf8), on: conn, cancelAfter: true); return
        }
        do {
            let (localMsg, localEph) = try EncryptedSessionCipher.makeHandshake(identity: identity)
            let cipher = try EncryptedSessionCipher.establish(
                localIdentity: identity,
                localMessage: localMsg,
                localEphemeral: localEph,
                remoteMessage: remoteMsg,
                allowlist: allowlist,
                localIsInitiator: false
            )
            let localBytes = try encoder.encode(localMsg)
            Self.sendRawFrame(type: .sessionHandshake, payload: localBytes, on: conn)
            activeConnections[cipher.remotePeerFingerprint] = (conn, cipher)
            let remote = Self.remoteHostString(of: conn)
            let remoteLAN = remote.flatMap { Self.isLANHost($0) ? $0 : nil }
            allowlist.updateConnection(
                fingerprint: cipher.remotePeerFingerprint,
                path: remoteLAN == nil ? .tailscaleDirect : .lanDirect,
                lanAddress: remoteLAN,
                tailscaleAddress: (remote != nil && remoteLAN == nil) ? remote : nil
            )
            onPeerConnected?(remoteMsg.identity, .tailscaleDirect)
            receiveEncryptedLoop(on: conn, cipher: cipher)
        } catch {
            Self.sendRawFrame(type: .reject, payload: Data("unapproved-or-invalid".utf8), on: conn)
            onPeerRejected?(remoteMsg.identity.fingerprint)
            conn.cancel()
        }
    }

    private func receiveEncryptedLoop(on conn: NWConnection, cipher: EncryptedSessionCipher) {
        Self.receiveRawFrame(on: conn) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure:
                self.activeConnections.removeValue(forKey: cipher.remotePeerFingerprint)
                conn.cancel()
            case .success(let (frameType, body)):
                guard frameType == .encryptedEnvelope,
                      let plaintext = try? cipher.open(body),
                      let envelope = try? CoopEnvelope.decodeWire(plaintext) else {
                    self.activeConnections.removeValue(forKey: cipher.remotePeerFingerprint)
                    conn.cancel()
                    return
                }
                self.onEnvelopeReceived?(envelope, cipher.remotePeerFingerprint)
                self.receiveEncryptedLoop(on: conn, cipher: cipher)
            }
        }
    }

    // Wire framing: [1-byte FrameType][4-byte big-endian payload length][payload]
    private static func sendRawFrame(type: FrameType, payload: Data, on conn: NWConnection, cancelAfter: Bool = false) {
        var framed = Data()
        framed.reserveCapacity(5 + payload.count)
        framed.append(type.rawValue)
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { framed.append(contentsOf: $0) }
        framed.append(payload)
        if cancelAfter {
            conn.send(content: framed, completion: .contentProcessed { _ in
                conn.cancel()
            })
        } else {
            conn.send(content: framed, completion: .idempotent)
        }
    }

    private static func receiveRawFrame(on conn: NWConnection, completion: @escaping @Sendable (Result<(FrameType, Data), Error>) -> Void) {
        conn.receive(minimumIncompleteLength: 5, maximumLength: 5) { header, _, isComplete, error in
            if let error { completion(.failure(error)); return }
            guard !isComplete, let header, header.count == 5,
                  let frameType = FrameType(rawValue: header[0]) else {
                completion(.failure(CoopCryptoError.malformedPacket)); return
            }
            let len = Int(header.subdata(in: 1..<5).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })
            guard len > 0, len <= CoopEnvelope.maxPacketBytes + 64 else {
                completion(.failure(CoopCryptoError.malformedPacket)); return
            }
            conn.receive(minimumIncompleteLength: len, maximumLength: len) { body, _, _, err in
                if let err { completion(.failure(err)); return }
                guard let body, body.count == len else {
                    completion(.failure(CoopCryptoError.malformedPacket)); return
                }
                completion(.success((frameType, body)))
            }
        }
    }
}
