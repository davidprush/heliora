import CryptoKit
import Foundation
@testable import HelioraCore
import HelioraUI
import XCTest

final class CrossNetworkAndExplorationTests: XCTestCase {
    func testBenchmarkCatalogAndRecordFormatting() throws {
        XCTAssertEqual(BenchmarkCatalog.coreScenes.count, 8)
        XCTAssertEqual(BenchmarkCatalog.trackedExtendedScenes.count, 9)
        XCTAssertTrue(BenchmarkCatalog.coreScenes.contains("Solar Orrery"))
        XCTAssertTrue(BenchmarkCatalog.trackedExtendedScenes.contains("Preset, Live MLX transfer sweep, seat 3"))
        XCTAssertTrue(BenchmarkCatalog.trackedExtendedScenes.contains("63-earth-sea-hover"))

        let rec = BenchmarkRecord(
            scene: "Solar Orrery", set: .core, device: "Apple M1", width: 2560, height: 1600, frames: 300,
            avgMs: 4.82, p50Ms: 4.79, p95Ms: 4.96, p99Ms: 5.10, maxMs: 5.40,
            gpuAvgMs: 3.12, fps: 207.5, ramMB: 512.0, terrainMB: 0.0
        )
        let json = try rec.jsonLine()
        let decoded = try JSONDecoder().decode(BenchmarkRecord.self, from: Data(json.utf8))
        XCTAssertEqual(decoded, rec)
        XCTAssertTrue(rec.csvLine.contains("\"Solar Orrery\",core"))

        let modes = BenchmarkCatalog.classifyClockModes(gpuAverages: [4.1, 4.2, 6.3, 6.5, 4.0])
        XCTAssertEqual(modes, ["fast", "fast", "slow", "slow", "fast"])
    }

    func testPairingHandshakeAndCodeLimits() throws {
        let hostID = PeerIdentity(displayName: "Host-Mac")
        let joinID = PeerIdentity(displayName: "Explorer-Mac")

        let hostHalf = PairingHandshake.Half(identity: hostID)
        let joinHalf = PairingHandshake.Half(identity: joinID)

        // Matching 6-digit code derives identical transcript keys and verification symbols/numbers.
        let hostKey = try PairingHandshake.deriveTranscriptKey(local: hostHalf, remote: joinHalf.helloMessage, code: "482915", localIsHost: true)
        let joinKey = try PairingHandshake.deriveTranscriptKey(local: joinHalf, remote: hostHalf.helloMessage, code: "482915", localIsHost: false)
        let hostProof = PairingHandshake.computeProof(key: hostKey, role: "host")
        let joinProof = PairingHandshake.computeProof(key: joinKey, role: "joiner")
        XCTAssertTrue(PairingHandshake.verifyProof(hostProof, key: joinKey, role: "host"))
        XCTAssertTrue(PairingHandshake.verifyProof(joinProof, key: hostKey, role: "joiner"))
        XCTAssertEqual(PairingVerification.derive(from: hostKey), PairingVerification.derive(from: joinKey))

        // Wrong code fails proof verification.
        let wrongKey = try PairingHandshake.deriveTranscriptKey(local: joinHalf, remote: hostHalf.helloMessage, code: "000000", localIsHost: false)
        XCTAssertFalse(PairingHandshake.verifyProof(hostProof, key: wrongKey, role: "host"))

        // Expiry and 5-attempt limit.
        let now = Date()
        var session = PairingCodeSession(code: "123456", now: now, ttl: 120)
        for _ in 0..<5 { try session.consumeAttempt(at: now.addingTimeInterval(10)) }
        XCTAssertThrowsError(try session.consumeAttempt(at: now.addingTimeInterval(11))) { err in
            XCTAssertEqual(err as? CoopCryptoError, .attemptsExceeded)
        }
        var expired = PairingCodeSession(code: "123456", now: now, ttl: 120)
        XCTAssertThrowsError(try expired.consumeAttempt(at: now.addingTimeInterval(121))) { err in
            XCTAssertEqual(err as? CoopCryptoError, .codeExpired)
        }
    }

    func testEncryptedSessionAuthAllowlistAndReplayProtection() throws {
        let hostID = PeerIdentity(displayName: "Host-Mac")
        let peerID = PeerIdentity(displayName: "Explorer-Mac")
        let strangerID = PeerIdentity(displayName: "Stranger-Mac")

        let hostStore = PeerAllowlistStore()
        let peerStore = PeerAllowlistStore()

        // Unapproved peer is refused before any session key is established.
        let (hMsg, hEph) = try EncryptedSessionCipher.makeHandshake(identity: hostID)
        let (sMsg, _) = try EncryptedSessionCipher.makeHandshake(identity: strangerID)
        XCTAssertThrowsError(try EncryptedSessionCipher.establish(
            localIdentity: hostID, localMessage: hMsg, localEphemeral: hEph,
            remoteMessage: sMsg, allowlist: hostStore, localIsInitiator: false
        )) { err in
            XCTAssertEqual(err as? CoopCryptoError, .unapprovedPeer)
        }

        // Approve both sides.
        hostStore.approve(ApprovedPeer(id: peerID.fingerprint, displayName: peerID.displayName, signingPublicKey: peerID.signingPrivateKey.publicKey.rawRepresentation, agreementPublicKey: peerID.agreementPrivateKey.publicKey.rawRepresentation))
        peerStore.approve(ApprovedPeer(id: hostID.fingerprint, displayName: hostID.displayName, signingPublicKey: hostID.signingPrivateKey.publicKey.rawRepresentation, agreementPublicKey: hostID.agreementPrivateKey.publicKey.rawRepresentation))

        let (pMsg, pEph) = try EncryptedSessionCipher.makeHandshake(identity: peerID)
        let hostCipher = try EncryptedSessionCipher.establish(localIdentity: hostID, localMessage: hMsg, localEphemeral: hEph, remoteMessage: pMsg, allowlist: hostStore, localIsInitiator: false)
        let peerCipher = try EncryptedSessionCipher.establish(localIdentity: peerID, localMessage: pMsg, localEphemeral: pEph, remoteMessage: hMsg, allowlist: peerStore, localIsInitiator: true)

        let payload = Data("heliora-v2-encrypted-flight-frame".utf8)
        let sealed0 = try peerCipher.seal(payload)
        let sealed1 = try peerCipher.seal(Data("frame-1".utf8))

        // Out-of-order packet rejected before counter advances.
        XCTAssertThrowsError(try hostCipher.open(sealed1)) { err in
            XCTAssertEqual(err as? CoopCryptoError, .replayOrOutOfOrder)
        }
        // Valid packet opens cleanly.
        XCTAssertEqual(try hostCipher.open(sealed0), payload)
        // Replayed packet rejected.
        XCTAssertThrowsError(try hostCipher.open(sealed0)) { err in
            XCTAssertEqual(err as? CoopCryptoError, .replayOrOutOfOrder)
        }
        // Tampered packet rejected.
        var tampered = sealed1
        tampered[tampered.count - 1] ^= 0xFF
        XCTAssertThrowsError(try hostCipher.open(tampered)) { err in
            XCTAssertEqual(err as? CoopCryptoError, .authenticationFailed)
        }
    }

    func testOrderedFallbackResolverAndProtocolEnvelope() async throws {
        let candidates = OrderedFallbackResolver.buildCandidates(
            bonjourHost: "peer.local",
            lastLANAddress: "192.0.2.10",
            tailscaleAddress: "explorer-mac.tailnet-example.ts.net",
            port: 47820
        )
        XCTAssertEqual(candidates.map(\.path), [.lanBonjour, .lanDirect, .tailscaleDirect])

        // Stops at first success (LAN wins over Tailscale).
        let (firstWin, firstAttempts) = await OrderedFallbackResolver.resolve(candidates: candidates) { c in
            (c.path == .lanBonjour, c.path == .lanBonjour ? "ok" : "skip")
        }
        XCTAssertEqual(firstWin?.path, .lanBonjour)
        XCTAssertEqual(firstAttempts.count, 1)

        // Falls through LAN -> last LAN -> Tailscale.
        let (tsWin, tsAttempts) = await OrderedFallbackResolver.resolve(candidates: candidates) { c in
            (c.path == .tailscaleDirect, c.path == .tailscaleDirect ? "ok" : "timeout")
        }
        XCTAssertEqual(tsWin?.path, .tailscaleDirect)
        XCTAssertEqual(tsAttempts.map(\.candidate.path), [.lanBonjour, .lanDirect, .tailscaleDirect])

        // LAN-only mode excludes Tailscale.
        let lanOnly = OrderedFallbackResolver.buildCandidates(
            bonjourHost: "peer.local", lastLANAddress: "192.0.2.10",
            tailscaleAddress: "explorer-mac.tailnet-example.ts.net", lanOnlyMode: true
        )
        XCTAssertEqual(lanOnly.map(\.path), [.lanBonjour, .lanDirect])

        // Protocol v2 envelope round-trip.
        let cue = SharedDirectorCue(preset: .jovianSystem, startSimulationTime: 500, isPaused: false, stepIndex: 2, resetCount: 1)
        let env = CoopEnvelope(kind: .directorCue, senderFingerprint: "7C2A · 91F0 · 4B6D", sessionID: "HELIORA-2549", sequence: 7, directorCue: cue)
        let wire = try env.encodeWire()
        XCTAssertEqual(try CoopEnvelope.decodeWire(wire), env)
    }

    func testInterpolatorAndReconnectStateMachine() {
        var interp = RemoteShipInterpolator()
        interp.push(RemoteShipSnapshot(timestamp: 1.0, position: Vec3(0, 0, 0), velocity: Vec3(10, 0, 0), throttle: 0.5))
        interp.push(RemoteShipSnapshot(timestamp: 1.1, position: Vec3(1, 0, 0), velocity: Vec3(10, 0, 0), throttle: 0.5))

        let mid = interp.sample(at: 1.05)
        XCTAssertNotNil(mid)
        XCTAssertEqual(mid!.position.x, 0.5, accuracy: 1e-6)
        XCTAssertFalse(mid!.isStale)

        // Bounded extrapolation <= 250 ms.
        let ext = interp.sample(at: 1.30)
        XCTAssertNotNil(ext)
        XCTAssertFalse(ext!.isStale)
        XCTAssertEqual(ext!.position.x, 3.0, accuracy: 1e-6)

        // Beyond 250 ms clamps and marks stale.
        let stale = interp.sample(at: 2.0)
        XCTAssertNotNil(stale)
        XCTAssertTrue(stale!.isStale)
        XCTAssertEqual(stale!.position.x, 3.5, accuracy: 1e-6)

        // Adaptive rate & median RTT.
        for rtt in [40.0, 44.0, 46.0, 48.0] { interp.recordRTT(rttMs: rtt) }
        XCTAssertEqual(interp.recommendedSendRateHz, 20.0)
        for _ in 0..<8 { interp.recordRTT(rttMs: 180.0) }
        XCTAssertEqual(interp.recommendedSendRateHz, 10.0)

        // Reconnect state machine.
        let t0 = Date()
        var sm = ReconnectStateMachine()
        sm.markSynced()
        sm.onConnectionDropped(at: t0)
        XCTAssertTrue(sm.tick(at: t0.addingTimeInterval(10)))
        sm.onReconnected()
        XCTAssertEqual(sm.health, .synced)
        XCTAssertTrue(sm.needsResync)
        sm.onConnectionDropped(at: t0)
        XCTAssertFalse(sm.tick(at: t0.addingTimeInterval(31)))
        XCTAssertEqual(sm.health, .soloOffline)
    }

    func testLoopbackCrossNetworkPairEncryptSyncDirectorAndRevoke() throws {
        let hostID = PeerIdentity(displayName: "Loopback-Host")
        let joinID = PeerIdentity(displayName: "Loopback-Joiner")
        let hostStore = PeerAllowlistStore()
        let joinStore = PeerAllowlistStore()

        let host = CrossNetworkCoopTransport(identity: hostID, allowlist: hostStore)
        let joiner = CrossNetworkCoopTransport(identity: joinID, allowlist: joinStore)
        defer { host.stop(); joiner.stop() }

        let ready = expectation(description: "listener ready")
        final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }
        let boundPort = Box<UInt16>(0)
        host.onListenerReady = { p in boundPort.value = p; ready.fulfill() }
        _ = host.beginPairingWindow(code: "654321")
        try host.startListening(port: 0, bindLoopbackOnly: true, advertiseBonjour: false)
        wait(for: [ready], timeout: 5)
        XCTAssertGreaterThan(boundPort.value, 0)

        // 1. Pair over 127.0.0.1
        let paired = expectation(description: "paired")
        let sasJoin = Box<PairingVerification?>(nil)
        joiner.pairWithHost(host: "127.0.0.1", port: boundPort.value, code: "654321") { res in
            if case .success(let (_, sas)) = res { sasJoin.value = sas }
            paired.fulfill()
        }
        wait(for: [paired], timeout: 5)
        XCTAssertNotNil(sasJoin.value)
        XCTAssertTrue(hostStore.isApproved(fingerprint: joinID.fingerprint, signingPublicKey: joinID.signingPrivateKey.publicKey.rawRepresentation))

        // 2. Encrypted session + Shared Demo Director cue
        let connected = expectation(description: "connected")
        let gotCue = expectation(description: "director cue")
        let receivedPreset = Box<DemoDirectorPreset?>(nil)
        joiner.onEnvelopeReceived = { env, _ in
            if env.kind == .directorCue {
                receivedPreset.value = env.directorCue?.preset
                gotCue.fulfill()
            }
        }
        host.onPeerConnected = { peer, _ in
            let cue = SharedDirectorCue(preset: .saturnRingSkim, startSimulationTime: 120, isPaused: false, stepIndex: 1, resetCount: 0)
            host.send(CoopEnvelope(kind: .directorCue, senderFingerprint: hostID.fingerprint, sessionID: "HELIORA-2549", sequence: 1, directorCue: cue), to: peer.fingerprint)
        }
        joiner.connectToApprovedHost(host: "127.0.0.1", port: boundPort.value, path: .lanDirect) { res in
            if case .success = res { connected.fulfill() }
        }
        wait(for: [connected, gotCue], timeout: 5)
        XCTAssertEqual(receivedPreset.value, .saturnRingSkim)

        // 3. Revoke -> subsequent connection rejected
        host.revokeAndDisconnect(fingerprint: joinID.fingerprint)
        let rejected = expectation(description: "revoked peer rejected")
        let joiner2 = CrossNetworkCoopTransport(identity: joinID, allowlist: joinStore)
        defer { joiner2.stop() }
        joiner2.connectToApprovedHost(host: "127.0.0.1", port: boundPort.value, path: .lanDirect) { res in
            if case .failure = res { rejected.fulfill() }
        }
        wait(for: [rejected], timeout: 5)
    }

    func testSharedExplorationFeatures() {
        var engine = CoopChallengeEngine()
        engine.start(.ringEscort)
        for s in CoopChallengeID.ringEscort.steps { engine.completeStep(s) }
        XCTAssertEqual(engine.completedCount, 1)
        let payload = engine.syncPayload()
        var remote = CoopChallengeEngine()
        remote.applyRemote(payload)
        XCTAssertEqual(remote.completedCount, 1)

        var tour = GuidedTourState()
        tour.activeChapter = .innerPlanets
        tour.nextChapter()
        XCTAssertEqual(tour.activeChapter, .marsDescent)
        tour.previousChapter()
        XCTAssertEqual(tour.activeChapter, .innerPlanets)

        let events = SkyEventsCalendar.upcomingEvents(after: SimulationTime.campaignStart, limit: 8)
        XCTAssertFalse(events.isEmpty)
    }

    private final class LocalPortBox: @unchecked Sendable { var value: UInt16 = 0 }

    func testRealSocketFallbackResolverOnLoopback() async throws {
        // Bind a real TCP listener on an ephemeral 127.0.0.1 port, then probe a closed port first followed by the live port.
        let hostID = PeerIdentity(displayName: "Fallback-Host")
        let hostStore = PeerAllowlistStore()
        let transport = CrossNetworkCoopTransport(identity: hostID, allowlist: hostStore)
        defer { transport.stop() }
        let ready = expectation(description: "listener ready")
        let boundPort = LocalPortBox()
        transport.onListenerReady = { port in
            boundPort.value = port
            ready.fulfill()
        }
        try transport.startListening(port: 0, bindLoopbackOnly: true, advertiseBonjour: false)
        await fulfillment(of: [ready], timeout: 5)
        XCTAssertNotEqual(boundPort.value, 0)

        let candidates = [
            FallbackCandidate(path: .lanBonjour, host: "127.0.0.1", port: 1, timeoutSeconds: 0.4),
            FallbackCandidate(path: .tailscaleDirect, host: "127.0.0.1", port: boundPort.value, timeoutSeconds: 2.0)
        ]
        let (chosen, attempts) = await OrderedFallbackResolver.resolveTCP(candidates: candidates)
        XCTAssertEqual(attempts.count, 2)
        XCTAssertFalse(attempts[0].succeeded)
        XCTAssertEqual(attempts[0].candidate.path, CoopTransportPath.lanBonjour)
        XCTAssertTrue(attempts[1].succeeded)
        XCTAssertEqual(chosen?.path, CoopTransportPath.tailscaleDirect)
        XCTAssertEqual(chosen?.port, boundPort.value as UInt16?)
    }

    func testAppModelEndToEndCoopPairingConnectDirectorCueAndRevoke() throws {
        let hostURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-vm-host-\(UUID().uuidString).json")
        let clientURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-vm-client-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: hostURL)
            try? FileManager.default.removeItem(at: clientURL)
        }

        let hostModel = AppModel(still: true, quiet: true, allowlistURL: hostURL, hostDisplayName: "VM-Host")
        let clientModel = AppModel(still: true, quiet: true, allowlistURL: clientURL, hostDisplayName: "VM-Client")
        defer {
            hostModel.stopCrossNetworkTransport()
            clientModel.stopCrossNetworkTransport()
        }

        // Start real host listener via AppModel
        try hostModel.startCrossNetworkHost(port: 0, code: "718293", bindLoopbackOnly: true)
        let deadline1 = Date().addingTimeInterval(5)
        while hostModel.crossNetListeningPort == 0 && Date() < deadline1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertNotEqual(hostModel.crossNetListeningPort, 0)

        // Step 1 ("Find -> Connect") -> Step 2 ("Compare" 4 symbols + 6 digits)
        clientModel.crossNetPeerAddressInput = "127.0.0.1:\(hostModel.crossNetListeningPort)"
        clientModel.pairingCodeDisplay = "718293"
        var pairDone = false
        var pairSucceeded = false
        clientModel.startPairingWithInputHost(code: "718293") { res in
            if case .success = res { pairSucceeded = true }
            pairDone = true
        }
        let deadline2 = Date().addingTimeInterval(8)
        while !pairDone && Date() < deadline2 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(pairSucceeded)
        XCTAssertEqual(clientModel.pairingStepIndex, 2)
        XCTAssertEqual(clientModel.pairingVerification.symbols.count, 4)
        XCTAssertEqual(clientModel.pairingVerification.number.replacingOccurrences(of: " ", with: "").count, 6)
        XCTAssertNotNil(clientModel.pendingPairedPeer)
        let hostFP = try XCTUnwrap(clientModel.pendingPairedPeer?.id)

        // Step 3 ("They Match · Allow") on both Macs. The host no longer trusts an incoming pairing before Allow.
        let hostPendingDeadline = Date().addingTimeInterval(5)
        while hostModel.pendingPairedPeer == nil && Date() < hostPendingDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertNotNil(hostModel.pendingPairedPeer)
        XCTAssertTrue(hostModel.peerAllowlist.allPeers().isEmpty)
        hostModel.approvePendingPairedPeer()
        clientModel.approvePendingPairedPeer()
        XCTAssertEqual(clientModel.pairingStepIndex, 3)
        XCTAssertEqual(clientModel.approvedPeers.count, 1)

        // Connect via real ordered fallback (closed port -> live port)
        var connectDone = false
        var connectOK = false
        let candidates = [
            FallbackCandidate(path: .lanBonjour, host: "127.0.0.1", port: 1, timeoutSeconds: 0.4),
            FallbackCandidate(path: .lanDirect, host: "127.0.0.1", port: hostModel.crossNetListeningPort, timeoutSeconds: 2.0)
        ]
        clientModel.connectCrossNetworkPeer(candidates: candidates) { ok in
            connectOK = ok
            connectDone = true
        }
        let deadline3 = Date().addingTimeInterval(8)
        while !connectDone && Date() < deadline3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(connectOK)
        XCTAssertTrue(clientModel.crossNetPeerConnected)
        XCTAssertEqual(clientModel.crossNetFallbackLog.count, 2)
        XCTAssertFalse(clientModel.crossNetFallbackLog[0].succeeded)
        XCTAssertTrue(clientModel.crossNetFallbackLog[1].succeeded)

        // Wait for host to register connected peer, then broadcast Shared Demo Director cue
        let deadline4 = Date().addingTimeInterval(5)
        while !hostModel.crossNetPeerConnected && Date() < deadline4 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(hostModel.crossNetPeerConnected)

        hostModel.broadcastDirectorPreset(.saturnRingSkim)
        let deadline5 = Date().addingTimeInterval(5)
        while clientModel.lastDirectorCue?.preset != .saturnRingSkim && Date() < deadline5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertEqual(clientModel.lastDirectorCue?.preset, .saturnRingSkim)

        // Revoke closes live connection and removes from allowlist
        clientModel.revokeApprovedPeer(hostFP)
        XCTAssertFalse(clientModel.crossNetPeerConnected)
        XCTAssertEqual(clientModel.crossNetTransport.activeConnectionCount, 0)
        XCTAssertTrue(clientModel.approvedPeers.isEmpty)
    }

    func testPostcardSavesRealSimulationDetails() {
        let model = AppModel(still: true, quiet: true)
        model.simulation.place(at: .mars, altitude: 650, refuel: true)
        model.simulation.issue(.jump(SimulationTime(year: 2549, month: 3, day: 15, hour: 12)))
        model.simulation.coopDeck.peers = [
            CoopPeerInfo(id: "p1", callsign: "ISV Meridian", role: .pilot, isLocal: true, pingMs: 0, lastTick: 10),
            CoopPeerInfo(id: "p2", callsign: "Explorer-Mac", role: .astrogator, isLocal: false, pingMs: 18, lastTick: 10)
        ]
        model.flightLogEntries.removeAll()
        model.saveFlightPostcard()
        XCTAssertEqual(model.flightLogEntries.count, 1)
        let entry = model.flightLogEntries[0]
        XCTAssertEqual(entry.title, "Postcard saved · Mars")
        XCTAssertTrue(entry.location.contains("Mars") && entry.location.contains("650 km orbit"), "Unexpected location: \(entry.location)")
        XCTAssertEqual(entry.simulationSol, 74)
        XCTAssertEqual(entry.crewSummary, "ISV Meridian + Explorer-Mac")
    }

    func testBenchmarkCatalogEntryNamesMatchBenchmarkOutput() {
        XCTAssertTrue(BenchmarkCatalog.trackedExtendedScenes.contains("Entry over Earth"))
        XCTAssertTrue(BenchmarkCatalog.trackedExtendedScenes.contains("Preset, Earth atmospheric entry, seat 3"))
        XCTAssertTrue(BenchmarkCatalog.trackedExtendedScenes.contains("Preset, Venus atmospheric entry, seat 3"))
        XCTAssertEqual(BenchmarkCatalog.coreScenes.count + BenchmarkCatalog.trackedExtendedScenes.count, 17)
    }

    func testGUIHostGeneratesCodeAndJoinerEntersItBeforeAllow() throws {
        let hostURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-gui-host-\(UUID().uuidString).json")
        let clientURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-gui-client-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: hostURL)
            try? FileManager.default.removeItem(at: clientURL)
        }
        let host = AppModel(still: true, quiet: true, allowlistURL: hostURL, hostDisplayName: "GUI-Host")
        let client = AppModel(still: true, quiet: true, allowlistURL: clientURL, hostDisplayName: "GUI-Client")
        defer { host.stopCrossNetworkTransport(); client.stopCrossNetworkTransport() }

        host.hostCrossNetworkFromGUI(bindLoopbackOnly: true)
        let deadline1 = Date().addingTimeInterval(5)
        while host.crossNetListeningPort == 0 && Date() < deadline1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(host.crossNetHosting)
        XCTAssertNotEqual(host.crossNetListeningPort, 0)
        XCTAssertEqual(host.pairingCodeDisplay.filter(\.isNumber).count, 6)
        XCTAssertNotEqual(host.pairingCodeDisplay, "000000")

        // Joiner cannot pair until the host's code is typed.
        client.crossNetPeerAddressInput = "127.0.0.1:\(host.crossNetListeningPort)"
        client.startPairingWithInputHost()
        XCTAssertEqual(client.crossNetStatusMessage, "Enter the 6-digit pairing code shown on the other Mac")
        XCTAssertNil(client.pendingPairedPeer)

        client.pairingCodeInput = host.pairingCodeDisplay
        var pairDone = false
        client.startPairingWithInputHost { _ in pairDone = true }
        let deadline2 = Date().addingTimeInterval(8)
        while !pairDone && Date() < deadline2 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(pairDone)
        XCTAssertNotNil(client.pendingPairedPeer)
        XCTAssertEqual(client.pairingVerification.symbols.count, 4)

        let deadline3 = Date().addingTimeInterval(5)
        while host.pendingPairedPeer == nil && Date() < deadline3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertNotNil(host.pendingPairedPeer)
        XCTAssertEqual(host.pairingVerification.symbols, client.pairingVerification.symbols)
        XCTAssertEqual(host.pairingVerification.number, client.pairingVerification.number)
        // Host must not trust the joiner before Allow.
        XCTAssertTrue(host.approvedPeers.isEmpty)
        XCTAssertTrue(host.peerAllowlist.allPeers().isEmpty)

        host.approvePendingPairedPeer()
        client.approvePendingPairedPeer()
        XCTAssertEqual(host.approvedPeers.count, 1)
        XCTAssertEqual(client.approvedPeers.count, 1)
        XCTAssertEqual(host.pairingStepIndex, 3)
    }

    func testGUIRejectDoesNotApproveIncomingPairing() throws {
        let hostURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-gui-reject-host-\(UUID().uuidString).json")
        let clientURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-gui-reject-client-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: hostURL)
            try? FileManager.default.removeItem(at: clientURL)
        }
        let host = AppModel(still: true, quiet: true, allowlistURL: hostURL, hostDisplayName: "GUI-Host")
        let client = AppModel(still: true, quiet: true, allowlistURL: clientURL, hostDisplayName: "GUI-Client")
        defer { host.stopCrossNetworkTransport(); client.stopCrossNetworkTransport() }
        host.hostCrossNetworkFromGUI(bindLoopbackOnly: true)
        let deadline1 = Date().addingTimeInterval(5)
        while host.crossNetListeningPort == 0 && Date() < deadline1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        client.crossNetPeerAddressInput = "127.0.0.1:\(host.crossNetListeningPort)"
        client.pairingCodeInput = host.pairingCodeDisplay
        var done = false
        client.startPairingWithInputHost { _ in done = true }
        let deadline2 = Date().addingTimeInterval(8)
        while (!done || host.pendingPairedPeer == nil) && Date() < deadline2 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertNotNil(host.pendingPairedPeer)
        host.rejectPendingPairedPeer()
        client.rejectPendingPairedPeer()
        XCTAssertTrue(host.peerAllowlist.allPeers().isEmpty)
        XCTAssertTrue(client.peerAllowlist.allPeers().isEmpty)
        XCTAssertEqual(host.pairingStepIndex, 1)
    }

    func testPeerIdentitySurvivesRelaunchWithPrivateFilePermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-identity-\(UUID().uuidString)", isDirectory: true)
        let file = dir.appendingPathComponent("identity.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = AppModel(still: true, quiet: true, allowlistURL: dir.appendingPathComponent("allow-a.json"), hostDisplayName: "Relaunch-Mac", identityURL: file)
        let fingerprint = first.crossNetIdentity.fingerprint
        let signing = first.crossNetIdentity.signingPrivateKey.rawRepresentation
        XCTAssertFalse(fingerprint.isEmpty)

        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? -1
        XCTAssertEqual(mode & 0o777, 0o600)

        let second = AppModel(still: true, quiet: true, allowlistURL: dir.appendingPathComponent("allow-b.json"), hostDisplayName: "Relaunch-Mac", identityURL: file)
        XCTAssertEqual(second.crossNetIdentity.fingerprint, fingerprint)
        XCTAssertEqual(second.crossNetIdentity.signingPrivateKey.rawRepresentation, signing)
        XCTAssertEqual(second.crossNetIdentity.agreementPrivateKey.rawRepresentation, first.crossNetIdentity.agreementPrivateKey.rawRepresentation)

        let again = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(((again[.posixPermissions] as? NSNumber)?.intValue ?? -1) & 0o777, 0o600)
    }

    func testLobbyUsesSavedLastLANAddressAndDoesNotInventLocalName() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-lan-\(UUID().uuidString)", isDirectory: true)
        let allow = dir.appendingPathComponent("allow.json")
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(still: true, quiet: true, allowlistURL: allow, hostDisplayName: "LAN-Mac")
        model.peerAllowlist.approve(ApprovedPeer(
            id: "AA11 · BB22 · CC33",
            displayName: "Saved-Mac",
            signingPublicKey: Data([1]),
            agreementPublicKey: Data([2]),
            lastLANAddress: "127.0.0.1",
            tailscaleAddress: "saved-mac.tailnet-example.ts.net",
            port: 1,
            lastPath: .lanDirect
        ))
        model.crossNetPeerAddressInput = "saved-mac.tailnet-example.ts.net"
        var done = false
        model.connectCrossNetworkPeer { _ in done = true }
        let deadline = Date().addingTimeInterval(6)
        while !done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(done)
        XCTAssertFalse(model.crossNetFallbackLog.contains { $0.candidate.host.hasSuffix(".local") && $0.candidate.host != "saved-mac.tailnet-example.ts.net" })
        XCTAssertEqual(model.crossNetFallbackLog.first?.candidate.host, "127.0.0.1")
        XCTAssertEqual(model.crossNetFallbackLog.first?.candidate.path, .lanDirect)
        XCTAssertTrue(model.crossNetFallbackLog.contains { $0.candidate.host == "saved-mac.tailnet-example.ts.net" })
    }

    func testPairingPermissionIsStoredAndEnforced() throws {
        let model = AppModel(still: true, quiet: true, allowlistURL: FileManager.default.temporaryDirectory.appendingPathComponent("heliora-perm-\(UUID().uuidString).json"))
        let peer = ApprovedPeer(id: "DD44 · EE55 · FF66", displayName: "Viewer-Mac", signingPublicKey: Data([3]), agreementPublicKey: Data([4]))
        model.pendingPairedPeer = peer
        model.pairingPermissionChoice = "Demo Viewer"
        model.approvePendingPairedPeer()
        XCTAssertEqual(model.peerAllowlist.peer(for: peer.id)?.permission, "Demo Viewer")

        let cue = SharedDirectorCue(preset: .saturnRingSkim, startSimulationTime: 10, isPaused: false, stepIndex: 0, resetCount: 0, followDirectorCamera: false)
        model.receiveDirectorCue(cue, from: peer.id)
        XCTAssertNil(model.lastDirectorCue)

        model.peerPermissions[peer.id] = "Ask Each Time"
        model.receiveDirectorCue(cue, from: peer.id)
        XCTAssertNil(model.lastDirectorCue)
        XCTAssertEqual(model.pendingDirectorCue?.preset, .saturnRingSkim)
        model.acceptPendingDirectorCue()
        XCTAssertEqual(model.lastDirectorCue?.preset, .saturnRingSkim)

        model.peerPermissions[peer.id] = "Crew & Director"
        model.lastDirectorCue = nil
        model.receiveDirectorCue(cue, from: peer.id)
        XCTAssertEqual(model.lastDirectorCue?.preset, .saturnRingSkim)
    }

    func testPairingOverLoopbackSavesLastLANAddress() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-savelan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = AppModel(still: true, quiet: true, allowlistURL: dir.appendingPathComponent("host.json"), hostDisplayName: "Host-Mac")
        let client = AppModel(still: true, quiet: true, allowlistURL: dir.appendingPathComponent("client.json"), hostDisplayName: "Client-Mac")
        try host.startCrossNetworkHost(port: 0, code: "246810", bindLoopbackOnly: true)
        let ready = Date().addingTimeInterval(5)
        while host.crossNetListeningPort == 0 && Date() < ready {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let port = host.crossNetListeningPort
        XCTAssertGreaterThan(port, 0)
        client.crossNetPeerAddressInput = "127.0.0.1:\(port)"
        client.pairingCodeInput = "246810"
        var paired = false
        client.startPairingWithInputHost { result in
            if case .success = result { paired = true }
        }
        let deadline = Date().addingTimeInterval(8)
        while (!paired || host.pendingPairedPeer == nil) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(paired)
        XCTAssertEqual(client.pendingPairedPeer?.lastLANAddress, "127.0.0.1")
        XCTAssertNil(client.pendingPairedPeer?.tailscaleAddress)
        client.approvePendingPairedPeer()
        host.approvePendingPairedPeer()
        XCTAssertEqual(client.approvedPeers.first?.lastLANAddress, "127.0.0.1")
        let hostLAN = host.approvedPeers.first?.lastLANAddress
        XCTAssertEqual(hostLAN, "127.0.0.1", "host should remember the joiner loopback address, got \(String(describing: hostLAN))")
        host.stopCrossNetworkTransport()
        client.stopCrossNetworkTransport()
    }
}
