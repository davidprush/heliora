import Foundation
import Network
import simd

/// Non-combat multi-crew and wingman roles for Multi-Mac LAN Co-Op flight decks.
public enum CoopRole: String, CaseIterable, Codable, Sendable, Identifiable {
    case pilot
    case astrogator
    case evaSpecialist
    case roverSpecialist
    case wingman

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pilot: return "Pilot"
        case .astrogator: return "Astrogator"
        case .evaSpecialist: return "EVA"
        case .roverSpecialist: return "Rover"
        case .wingman: return "Wingman"
        }
    }

    public var responsibility: String {
        switch self {
        case .pilot: return "Primary helm, torch throttle & atmospheric entry attitude"
        case .astrogator: return "Orbital planner, MLX rendezvous & aerobraking guidance"
        case .evaSpecialist: return "Zero-G EVA suit thrusters, tether & station inspection"
        case .roverSpecialist: return "Surface rover navigation, core sampling & outpost siting"
        case .wingman: return "Allied ISV Meridian formation flight & escort telemetry"
        }
    }
}

/// Connection lifecycle for local-network Bonjour co-op with automatic offline solo fallback.
public enum CoopConnectionMode: String, CaseIterable, Codable, Sendable {
    case soloOffline
    case hostingLAN
    case browsingLAN
    case syncedLAN

    public var title: String {
        switch self {
        case .soloOffline: return "Solo Offline"
        case .hostingLAN: return "Hosting LAN"
        case .browsingLAN: return "Scanning LAN"
        case .syncedLAN: return "LAN Synced"
        }
    }
}

/// A crew member or wingman participating in a local non-combat co-op session.
public struct CoopPeerInfo: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var callsign: String
    public var role: CoopRole
    public var isLocal: Bool
    public var pingMs: Double
    public var lastTick: UInt64

    public init(id: String, callsign: String, role: CoopRole, isLocal: Bool, pingMs: Double, lastTick: UInt64) {
        self.id = id
        self.callsign = callsign
        self.role = role
        self.isLocal = isLocal
        self.pingMs = pingMs
        self.lastTick = lastTick
    }
}

/// Deterministic Codable state-sync packet exchanged across Macs over Bonjour LAN (_heliora-coop._tcp).
public struct CoopSyncFrame: Codable, Equatable, Sendable {
    public var sessionID: String
    public var peerID: String
    public var callsign: String
    public var role: CoopRole
    public var tick: UInt64
    public var simulationTime: Double
    public var referenceBody: BodyID
    public var shipPositionKm: [Double]
    public var shipVelocityKmS: [Double]
    public var throttle: Double
    public var evaActive: Bool
    public var roverDeployed: Bool
    public var wingmanFormationActive: Bool
    public var stateChecksum: UInt64
    public var pingMs: Double
    public var crewRoster: [CoopPeerInfo]

    public init(
        sessionID: String,
        peerID: String,
        callsign: String,
        role: CoopRole,
        tick: UInt64,
        simulationTime: Double,
        referenceBody: BodyID,
        shipPositionKm: [Double],
        shipVelocityKmS: [Double],
        throttle: Double,
        evaActive: Bool,
        roverDeployed: Bool,
        wingmanFormationActive: Bool,
        pingMs: Double,
        crewRoster: [CoopPeerInfo]
    ) {
        self.sessionID = sessionID
        self.peerID = peerID
        self.callsign = callsign
        self.role = role
        self.tick = tick
        self.simulationTime = simulationTime
        self.referenceBody = referenceBody
        self.shipPositionKm = shipPositionKm
        self.shipVelocityKmS = shipVelocityKmS
        self.throttle = throttle
        self.evaActive = evaActive
        self.roverDeployed = roverDeployed
        self.wingmanFormationActive = wingmanFormationActive
        self.pingMs = pingMs
        self.crewRoster = crewRoster
        self.stateChecksum = Self.computeChecksum(
            tick: tick,
            referenceBody: referenceBody,
            shipPositionKm: shipPositionKm,
            shipVelocityKmS: shipVelocityKmS,
            throttle: throttle,
            evaActive: evaActive,
            roverDeployed: roverDeployed
        )
    }

    /// Deterministic FNV-1a 64-bit checksum over quantized state for lockstep convergence verification.
    public static func computeChecksum(
        tick: UInt64,
        referenceBody: BodyID,
        shipPositionKm: [Double],
        shipVelocityKmS: [Double],
        throttle: Double,
        evaActive: Bool,
        roverDeployed: Bool
    ) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        func mix(_ value: UInt64) {
            hash ^= value
            hash &*= 1_099_511_628_211
        }
        mix(tick)
        mix(UInt64(referenceBody.ordinal))
        for v in shipPositionKm { mix(UInt64(bitPattern: Int64((v * 1000.0).rounded()))) }
        for v in shipVelocityKmS { mix(UInt64(bitPattern: Int64((v * 10_000.0).rounded()))) }
        mix(UInt64(bitPattern: Int64((throttle * 1000.0).rounded())))
        mix(evaActive ? 1 : 0)
        mix(roverDeployed ? 1 : 0)
        return hash
    }

    public func verifyChecksum() -> Bool {
        let expected = Self.computeChecksum(
            tick: tick,
            referenceBody: referenceBody,
            shipPositionKm: shipPositionKm,
            shipVelocityKmS: shipVelocityKmS,
            throttle: throttle,
            evaActive: evaActive,
            roverDeployed: roverDeployed
        )
        return expected == stateChecksum
    }

    public func encodePacket() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decodePacket(_ data: Data) throws -> CoopSyncFrame {
        try JSONDecoder().decode(CoopSyncFrame.self, from: data)
    }
}

/// Non-combat Multi-Mac LAN Co-Op Flight Deck state with deterministic sync & clean solo offline fallback.
public struct CoopFlightDeckState: Sendable {
    public static let bonjourServiceType = "_heliora-coop._tcp"

    public var mode: CoopConnectionMode = .soloOffline
    public var sessionID: String = "HELIORA-2549"
    public var localPeerID: String = "local-helm"
    public var localCallsign: String = "ISV Meridian"
    public var localRole: CoopRole = .pilot
    public var wingmanFormation: Bool = false
    /// Formation offset of allied wingman ISV Meridian relative to lead ship axes (+x fwd, +y port, +z dorsal), in metres.
    public var wingmanOffsetMeters: Vec3 = Vec3(-26.0, 44.0, 12.0)
    public var peers: [CoopPeerInfo] = [
        CoopPeerInfo(id: "local-helm", callsign: "ISV Meridian", role: .pilot, isLocal: true, pingMs: 0.0, lastTick: 0)
    ]
    public var lastSyncTick: UInt64 = 0
    public var lastChecksum: UInt64 = 0
    public var averagePingMs: Double = 0.0
    public var statusSummary: String = "Solo offline ready · Bonjour LAN standby"

    public init() {}

    /// Updates local crew role and refreshes local peer entry cleanly.
    public mutating func setLocalRole(_ role: CoopRole) {
        localRole = role
        if let idx = peers.firstIndex(where: { $0.isLocal }) {
            peers[idx].role = role
        } else {
            peers.insert(CoopPeerInfo(id: localPeerID, callsign: localCallsign, role: role, isLocal: true, pingMs: 0, lastTick: lastSyncTick), at: 0)
        }
    }

    /// Cleanly falls back to solo offline mode with zero network dependency.
    public mutating func enterSoloOffline() {
        mode = .soloOffline
        wingmanFormation = false
        averagePingMs = 0.0
        peers = [CoopPeerInfo(id: localPeerID, callsign: localCallsign, role: localRole, isLocal: true, pingMs: 0.0, lastTick: lastSyncTick)]
        statusSummary = "Solo offline ready · Bonjour LAN standby"
    }

    /// Stages a deterministic synced LAN multi-crew + wingman formation roster for preview & showcase.
    public mutating func stageSyncedWingmanDemo(tick: UInt64 = 1_240) {
        mode = .syncedLAN
        localRole = .pilot
        wingmanFormation = true
        lastSyncTick = tick
        averagePingMs = 1.4
        peers = [
            CoopPeerInfo(id: localPeerID, callsign: "ISV Meridian", role: .pilot, isLocal: true, pingMs: 0.0, lastTick: tick),
            CoopPeerInfo(id: "lan-astro-02", callsign: "Deck Astrogator", role: .astrogator, isLocal: false, pingMs: 1.2, lastTick: tick),
            CoopPeerInfo(id: "lan-wing-03", callsign: "ISV Horizon", role: .wingman, isLocal: false, pingMs: 1.6, lastTick: tick)
        ]
        statusSummary = "Bonjour _heliora-coop._tcp · 3 stations synced"
    }

    /// Captures a deterministic CoopSyncFrame from the current simulation state.
    public mutating func buildFrame(
        simulationTime: Double,
        referenceBody: BodyID,
        shipPosition: Vec3,
        shipVelocity: Vec3,
        throttle: Double,
        evaActive: Bool,
        roverDeployed: Bool
    ) -> CoopSyncFrame {
        lastSyncTick &+= 1
        if let idx = peers.firstIndex(where: { $0.isLocal }) {
            peers[idx].lastTick = lastSyncTick
        }
        let frame = CoopSyncFrame(
            sessionID: sessionID,
            peerID: localPeerID,
            callsign: localCallsign,
            role: localRole,
            tick: lastSyncTick,
            simulationTime: simulationTime,
            referenceBody: referenceBody,
            shipPositionKm: [shipPosition.x, shipPosition.y, shipPosition.z],
            shipVelocityKmS: [shipVelocity.x, shipVelocity.y, shipVelocity.z],
            throttle: throttle,
            evaActive: evaActive,
            roverDeployed: roverDeployed,
            wingmanFormationActive: wingmanFormation,
            pingMs: averagePingMs,
            crewRoster: peers
        )
        lastChecksum = frame.stateChecksum
        return frame
    }

    /// Applies an incoming remote CoopSyncFrame deterministically, converging tick, checksum, and crew roster.
    @discardableResult
    public mutating func applyRemoteFrame(_ frame: CoopSyncFrame) -> Bool {
        guard frame.sessionID == sessionID, frame.verifyChecksum() else { return false }
        lastSyncTick = max(lastSyncTick, frame.tick)
        lastChecksum = frame.stateChecksum
        mode = .syncedLAN
        if frame.wingmanFormationActive || frame.role == .wingman {
            wingmanFormation = true
        }
        let remotePeer = CoopPeerInfo(
            id: frame.peerID,
            callsign: frame.callsign,
            role: frame.role,
            isLocal: false,
            pingMs: frame.pingMs,
            lastTick: frame.tick
        )
        if let idx = peers.firstIndex(where: { $0.id == remotePeer.id }) {
            peers[idx] = remotePeer
        } else {
            peers.append(remotePeer)
        }
        let remotePings = peers.filter { !$0.isLocal }.map(\.pingMs)
        averagePingMs = remotePings.isEmpty ? 0.0 : remotePings.reduce(0, +) / Double(remotePings.count)
        statusSummary = "Bonjour _heliora-coop._tcp · \(peers.count) stations synced"
        return true
    }
}

/// Native Network.framework Bonjour (_heliora-coop._tcp) LAN discovery & peer transport.
/// Uses zero hardcoded hostnames or IP addresses and degrades gracefully to Solo Offline when unavailable.
public final class LANCoopTransport: @unchecked Sendable {
    private let queue = DispatchQueue(label: "heliora.lan.coop.transport", qos: .utility)
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connections: [NWConnection] = []
    public var onFrameReceived: ((CoopSyncFrame) -> Void)?
    public var onStatusChanged: ((CoopConnectionMode, String) -> Void)?

    public init() {}

    /// Advertises a local Bonjour _heliora-coop._tcp service with zero hardcoded IPs.
    public func startHosting(sessionName: String) {
        stop()
        do {
            let params = NWParameters.tcp
            params.includePeerToPeer = true
            let newListener = try NWListener(using: params)
            newListener.service = NWListener.Service(name: sessionName, type: CoopFlightDeckState.bonjourServiceType)
            newListener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.onStatusChanged?(.hostingLAN, "Hosting Bonjour \(CoopFlightDeckState.bonjourServiceType)")
                case .failed:
                    self?.onStatusChanged?(.soloOffline, "LAN unavailable · Solo offline fallback")
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            onStatusChanged?(.soloOffline, "LAN unavailable · Solo offline fallback")
        }
    }

    /// Browses local network Bonjour _heliora-coop._tcp sessions with zero hardcoded hostnames.
    public func startBrowsing() {
        stop()
        let descriptor = NWBrowser.Descriptor.bonjour(type: CoopFlightDeckState.bonjourServiceType, domain: "local.")
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let newBrowser = NWBrowser(for: descriptor, using: params)
        newBrowser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onStatusChanged?(.browsingLAN, "Scanning Bonjour \(CoopFlightDeckState.bonjourServiceType)")
            case .failed:
                self?.onStatusChanged?(.soloOffline, "LAN unavailable · Solo offline fallback")
            default:
                break
            }
        }
        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, let first = results.first else { return }
            let conn = NWConnection(to: first.endpoint, using: params)
            self.accept(conn)
        }
        newBrowser.start(queue: queue)
        browser = newBrowser
    }

    /// Broadcasts a Codable CoopSyncFrame to all connected LAN peers.
    public func broadcast(_ frame: CoopSyncFrame) {
        guard let data = try? frame.encodePacket() else { return }
        var framed = Data()
        var length = UInt32(data.count).bigEndian
        framed.append(Data(bytes: &length, count: 4))
        framed.append(data)
        queue.async { [weak self] in
            guard let self else { return }
            for conn in self.connections where conn.state == .ready {
                conn.send(content: framed, completion: .idempotent)
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.browser?.cancel()
            self.browser = nil
            for c in self.connections { c.cancel() }
            self.connections.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        connections.append(connection)
        connection.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                self?.onStatusChanged?(.syncedLAN, "Connected to Bonjour LAN crew")
                self?.receiveNext(on: connection)
            }
        }
        connection.start(queue: queue)
    }

    private func receiveNext(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] header, _, isComplete, error in
            guard let self, error == nil, !isComplete, let header, header.count == 4 else { return }
            let len = Int(header.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })
            guard len > 0 && len < 65_536 else { return }
            connection.receive(minimumIncompleteLength: len, maximumLength: len) { [weak self] body, _, _, err in
                guard let self, err == nil, let body, let frame = try? CoopSyncFrame.decodePacket(body) else { return }
                self.onFrameReceived?(frame)
                self.receiveNext(on: connection)
            }
        }
    }
}
