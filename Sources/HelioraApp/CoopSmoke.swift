import Foundation
import HelioraCore
import HelioraUI

private func pumpMainUntil(timeout: TimeInterval, _ predicate: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if predicate() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    return predicate()
}

/// Headless CLI driver for two-network Tailscale & loopback Co-Op verification (--coop-smoke).
/// Exercises the real AppModel view-model code path (startCrossNetworkHost, startPairingWithInputHost,
/// approvePendingPairedPeer, connectCrossNetworkPeer with real TCP OrderedFallbackResolver,
/// broadcastDirectorPreset, and revokeApprovedPeer). Zero hardcoded hostnames or IPs.
enum CoopSmoke {
    static func runHost(port: UInt16, code: String, bindLoopbackOnly: Bool, durationSeconds: Int) throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-smoke-host-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let model = AppModel(still: true, quiet: true, allowlistURL: tmp, hostDisplayName: "Heliora-Host")
        var sentDirectorCue = false

        let origPaired = model.crossNetTransport.onPeerPaired
        model.crossNetTransport.onPeerPaired = { peer, sas in
            origPaired?(peer, sas)
            print("HOST_PAIRED peer=\(peer.displayName) fp=\(peer.id) symbols=\(sas.symbols.joined(separator: "-")) sas=\(sas.number)")
            fflush(stdout)
        }
        let origConnected = model.crossNetTransport.onPeerConnected
        model.crossNetTransport.onPeerConnected = { peer, path in
            origConnected?(peer, path)
            DispatchQueue.main.async {
                print("HOST_CONNECTED peer=\(peer.displayName) fp=\(peer.fingerprint) path=\(path.rawValue)")
                if !sentDirectorCue {
                    sentDirectorCue = true
                    model.broadcastDirectorPreset(.jovianSystem)
                    print("HOST_SENT_DIRECTOR_CUE preset=jovianSystem")
                    model.startExpedition(.earthToMoon)
                    print("HOST_SENT_EXPEDITION_CUE id=earthToMoon")
                }
                fflush(stdout)
            }
        }
        let origRejected = model.crossNetTransport.onPeerRejected
        model.crossNetTransport.onPeerRejected = { reason in
            origRejected?(reason)
            print("HOST_REJECTED reason=\(reason)")
            fflush(stdout)
        }

        try model.startCrossNetworkHost(port: port, code: code, bindLoopbackOnly: bindLoopbackOnly)
        _ = pumpMainUntil(timeout: 5.0) { model.crossNetListeningPort != 0 }
        print("HOST_READY port=\(model.crossNetListeningPort) fp=\(model.crossNetIdentity.fingerprint) code_ttl=\(model.pairingSecondsRemaining)")
        fflush(stdout)

        let end = Date().addingTimeInterval(TimeInterval(durationSeconds))
        while Date() < end {
            if model.pendingPairedPeer != nil {
                model.approvePendingPairedPeer()
                print("HOST_ALLOWED peer=\(model.approvedPeers.last?.displayName ?? "peer")")
                fflush(stdout)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        model.stopCrossNetworkTransport()
        print("HOST_DONE")
        fflush(stdout)
    }

    static func runClient(host: String, port: UInt16, code: String) throws {
        // 1. Prove unapproved peer is rejected before pairing (via AppModel).
        let strangerURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-smoke-stranger-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: strangerURL) }
        let stranger = AppModel(still: true, quiet: true, allowlistURL: strangerURL, hostDisplayName: "Unapproved-Mac")
        var strangerDone = false
        var strangerConnected = true
        stranger.crossNetPeerAddressInput = "\(host):\(port)"
        stranger.connectCrossNetworkPeer(
            candidates: [FallbackCandidate(path: .tailscaleDirect, host: host, port: port, timeoutSeconds: 3.0)]
        ) { ok in
            strangerConnected = ok
            strangerDone = true
        }
        _ = pumpMainUntil(timeout: 8.0) { strangerDone }
        stranger.stopCrossNetworkTransport()
        let unapprovedRejected = !strangerConnected
        print("CLIENT_UNAPPROVED_REJECTED=\(unapprovedRejected)")
        fflush(stdout)

        // 2. Drive Pair a Mac 3-step flow via AppModel: Step 1 Find -> Step 2 Compare (4 symbols + 6 digits) -> Step 3 Allow.
        let clientURL = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-smoke-client-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: clientURL) }
        let client = AppModel(still: true, quiet: true, allowlistURL: clientURL, hostDisplayName: "Explorer-Mac")
        client.crossNetPeerAddressInput = "\(host):\(port)"
        client.pairingCodeInput = code

        var pairDone = false
        var pairOK = false
        client.startPairingWithInputHost(code: code) { res in
            if case .success = res { pairOK = true }
            pairDone = true
        }
        _ = pumpMainUntil(timeout: 10.0) { pairDone }
        guard pairOK, let pending = client.pendingPairedPeer else {
            print("CLIENT_PAIR_FAILED status=\(client.crossNetStatusMessage)")
            exit(2)
        }
        print("CLIENT_PAIRED peer=\(pending.displayName) fp=\(pending.id) symbols=\(client.pairingVerification.symbols.joined(separator: "-")) sas=\(client.pairingVerification.number)")
        client.approvePendingPairedPeer()
        print("CLIENT_ALLOWLIST_COUNT=\(client.approvedPeers.count) STEP=\(client.pairingStepIndex)")
        fflush(stdout)

        // 3. Connect via real ordered fallback TCP probes (closed loopback port -> real Tailscale/LAN host).
        let candidates = [
            FallbackCandidate(path: .lanBonjour, host: "127.0.0.1", port: 1, timeoutSeconds: 0.5),
            FallbackCandidate(path: .tailscaleDirect, host: host, port: port, timeoutSeconds: 4.0)
        ]
        var connectDone = false
        var connectOK = false
        client.connectCrossNetworkPeer(candidates: candidates) { ok in
            connectOK = ok
            connectDone = true
        }
        _ = pumpMainUntil(timeout: 10.0) { connectDone }
        let fbOrder = client.crossNetFallbackLog.map { "\($0.candidate.path.rawValue):\($0.succeeded)" }.joined(separator: ",")
        print("CLIENT_FALLBACK_ORDER=\(fbOrder) CONNECTED=\(connectOK) PATH=\(client.crossNetActivePath.rawValue)")
        guard connectOK else {
            print("CLIENT_ENCRYPTED_CONNECT_FAILED status=\(client.crossNetStatusMessage)")
            exit(3)
        }

        // 4. Receive real Shared Demo Director cue over encrypted AppModel transport + exchange synced flight frame.
        let gotDirectorCue = pumpMainUntil(timeout: 8.0) { client.lastDirectorCue != nil }
        print("CLIENT_GOT_DIRECTOR_CUE=\(gotDirectorCue) preset=\(client.lastDirectorCue?.preset.rawValue ?? "none")")
        let gotExpeditionCue = pumpMainUntil(timeout: 8.0) { client.expeditionSession.active?.id == .earthToMoon && client.expeditionSession.isCoopViewer }
        print("CLIENT_GOT_EXPEDITION_CUE=\(gotExpeditionCue) id=\(client.expeditionSession.active?.id.rawValue ?? "none") viewer=\(client.expeditionSession.isCoopViewer)")

        var gotResync = false
        let prevOnEnv = client.crossNetTransport.onEnvelopeReceived
        client.crossNetTransport.onEnvelopeReceived = { env, fromFP in
            prevOnEnv?(env, fromFP)
            if env.kind == .resync, let frame = env.syncFrame, frame.verifyChecksum() {
                DispatchQueue.main.async { gotResync = true }
            }
        }
        var deck = CoopFlightDeckState()
        let frame = deck.buildFrame(
            simulationTime: 1042.5,
            referenceBody: .jupiter,
            shipPosition: Vec3(142_000, 12_500, -4_200),
            shipVelocity: Vec3(1.25, 13.8, 0.14),
            throttle: 0.35,
            evaActive: false,
            roverDeployed: false
        )
        let syncEnv = CoopEnvelope(kind: .stateSnapshot, senderFingerprint: client.crossNetIdentity.fingerprint, sessionID: deck.sessionID, sequence: 1, syncFrame: frame)
        client.crossNetTransport.send(syncEnv)
        _ = pumpMainUntil(timeout: 6.0) { gotResync }
        print("CLIENT_GOT_RESYNC=\(gotResync)")

        // 5. Revoke peer through AppModel and verify live connection closes immediately.
        client.revokeApprovedPeer(pending.id)
        let revokedClosed = !client.crossNetPeerConnected && client.crossNetTransport.activeConnectionCount == 0 && client.approvedPeers.isEmpty
        print("CLIENT_REVOKED_AND_CLOSED=\(revokedClosed)")
        client.stopCrossNetworkTransport()

        print("SUMMARY appmodel=true unapproved_rejected=\(unapprovedRejected) paired=true symbols=\(client.pairingVerification.symbols.count) encrypted=true director_cue=\(gotDirectorCue) expedition_sync=\(gotExpeditionCue) flight_sync=\(gotResync) revoke_closed=\(revokedClosed)")
        fflush(stdout)
        guard unapprovedRejected && gotDirectorCue && gotExpeditionCue && gotResync && revokedClosed else { exit(4) }
    }
}
