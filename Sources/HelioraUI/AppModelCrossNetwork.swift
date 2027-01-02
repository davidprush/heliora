import Foundation
import HelioraCore

// MARK: - 1.15.0 Cross-Network Co-Op & Shared Exploration AppModel Actions

public extension AppModel {
    /// Wires all live CrossNetworkCoopTransport callbacks into AppModel's published UI state.
    func wireCrossNetworkCallbacks() {
        crossNetTransport.onListenerReady = { [weak self] port in
            DispatchQueue.main.async {
                guard let self else { return }
                self.crossNetListeningPort = port
                self.crossNetStatusMessage = "Listening on port \(port)"
                self.objectWillChange.send()
            }
        }
        crossNetTransport.onPeerPaired = { [weak self] peer, sas in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pairingVerification = sas
                self.pendingPairedPeer = peer
                self.pairingStepIndex = 2
                self.approvedPeers = self.peerAllowlist.allPeers()
                self.crossNetStatusMessage = "Compare symbols & digits with \(peer.displayName)"
                self.objectWillChange.send()
            }
        }
        crossNetTransport.onPeerConnected = { [weak self] peer, path in
            DispatchQueue.main.async {
                guard let self else { return }
                self.crossNetPeerConnected = true
                self.crossNetActivePath = path
                self.crossNetLinkHealth = .synced
                self.approvedPeers = self.peerAllowlist.allPeers()
                let peerInfo = CoopPeerInfo(
                    id: peer.fingerprint,
                    callsign: peer.displayName,
                    role: .astrogator,
                    isLocal: false,
                    pingMs: self.crossNetRTTMs,
                    lastTick: UInt64(max(0, Int(self.simulation.time.seconds)))
                )
                if let idx = self.simulation.coopDeck.peers.firstIndex(where: { $0.id == peer.fingerprint }) {
                    self.simulation.coopDeck.peers[idx] = peerInfo
                } else {
                    self.simulation.coopDeck.peers.append(peerInfo)
                }
                self.crossNetStatusMessage = "Encrypted session active with \(peer.displayName)"
                self.objectWillChange.send()
            }
        }
        crossNetTransport.onPeerRejected = { [weak self] reason in
            DispatchQueue.main.async {
                guard let self else { return }
                self.crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
                self.crossNetStatusMessage = reason
                self.objectWillChange.send()
            }
        }
        crossNetTransport.onEnvelopeReceived = { [weak self] envelope, fromFP in
            DispatchQueue.main.async {
                guard let self else { return }
                switch envelope.kind {
                case .directorCue:
                    if let cue = envelope.directorCue {
                        self.receiveDirectorCue(cue, from: fromFP)
                    }
                case .expeditionCue:
                    if let cue = envelope.expeditionCue {
                        self.receiveExpeditionCue(cue, from: fromFP)
                    }
                case .ping:
                    if let ping = envelope.ping {
                        let pong = CoopEnvelope(
                            kind: .pong,
                            senderFingerprint: self.crossNetIdentity.fingerprint,
                            sessionID: envelope.sessionID,
                            sequence: envelope.sequence + 1,
                            ping: ping
                        )
                        self.crossNetTransport.send(pong, to: fromFP)
                    }
                case .pong:
                    if let ping = envelope.ping {
                        let nowMs = Date().timeIntervalSince1970 * 1000.0
                        self.crossNetRTTMs = max(0, nowMs - ping.sentAtMs)
                    }
                case .stateSnapshot:
                    if let frame = envelope.syncFrame, frame.verifyChecksum() {
                        let ack = CoopEnvelope(
                            kind: .resync,
                            senderFingerprint: self.crossNetIdentity.fingerprint,
                            sessionID: envelope.sessionID,
                            sequence: envelope.sequence + 1,
                            syncFrame: frame,
                            statusNote: "resync-ok"
                        )
                        self.crossNetTransport.send(ack, to: fromFP)
                    }
                case .bye:
                    self.crossNetPeerConnected = self.crossNetTransport.activeConnectionCount > 0
                    self.crossNetLinkHealth = self.crossNetPeerConnected ? .synced : .reconnecting(secondsRemaining: 30)
                    self.simulation.coopDeck.peers.removeAll { $0.id == fromFP }
                    self.crossNetStatusMessage = "Peer ended session"
                default:
                    break
                }
                self.objectWillChange.send()
            }
        }
    }

    func clear115Panels() {
        showsCrossNetLobbyPanel = false
        showsPeerPairingPanel = false
        showsCoopChallengesPanel = false
        showsGuidedTourPanel = false
    }

    func openCrossNetworkLobby() {
        clear115Panels()
        approvedPeers = peerAllowlist.allPeers()
        showsCrossNetLobbyPanel = true
        objectWillChange.send()
    }

    func openPeerPairingPanel() {
        clear115Panels()
        showsPeerPairingPanel = true
        approvedPeers = peerAllowlist.allPeers()
        objectWillChange.send()
    }

    func openCoopChallengesPanel() {
        clear115Panels()
        showsCoopChallengesPanel = true
        objectWillChange.send()
    }

    func openGuidedTourPanel() {
        clear115Panels()
        solarSystemEvents = SkyEventsCalendar.upcomingEvents(after: simulation.time, limit: 8)
        showsGuidedTourPanel = true
        objectWillChange.send()
    }

    /// Starts the real encrypted CrossNetworkCoopTransport host listener and opens a 6-digit pairing window.
    func startCrossNetworkHost(port: UInt16 = 0, code: String? = nil, bindLoopbackOnly: Bool = false) throws {
        let session = crossNetTransport.beginPairingWindow(code: code)
        pairingCodeDisplay = session.code
        pairingSecondsRemaining = session.secondsRemaining()
        try crossNetTransport.startListening(port: port, bindLoopbackOnly: bindLoopbackOnly, advertiseBonjour: false)
        crossNetHosting = true
        pairingStepIndex = 1
        crossNetStatusMessage = "Hosting · share the pairing code with the other Mac"
        objectWillChange.send()
    }

    /// GUI action: host this Mac and generate a fresh one-time pairing code.
    func hostCrossNetworkFromGUI(bindLoopbackOnly: Bool = false) {
        do {
            try startCrossNetworkHost(port: OrderedFallbackResolver.defaultPort, bindLoopbackOnly: bindLoopbackOnly)
        } catch {
            // The usual port may be taken; fall back to an ephemeral port and show it.
            do {
                try startCrossNetworkHost(port: 0, bindLoopbackOnly: bindLoopbackOnly)
            } catch {
                crossNetHosting = false
                crossNetStatusMessage = "Could not host: \(error.localizedDescription)"
                objectWillChange.send()
            }
        }
    }

    func stopCrossNetworkTransport() {
        crossNetTransport.stop()
        crossNetListeningPort = 0
        crossNetPeerConnected = false
        crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
        crossNetStatusMessage = "Disconnected"
        objectWillChange.send()
    }

    func regeneratePairingCode() {
        let session = crossNetTransport.beginPairingWindow()
        pairingCodeDisplay = session.code
        pairingSecondsRemaining = session.secondsRemaining()
        objectWillChange.send()
    }

    /// Parses "host:port" or "host" into (host, port).
    static func parseHostAndPort(_ raw: String, defaultPort: UInt16 = OrderedFallbackResolver.defaultPort) -> (String, UInt16)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let colon = trimmed.lastIndex(of: ":"),
           let port = UInt16(trimmed[trimmed.index(after: colon)...]),
           !trimmed[..<colon].contains(":") {
            let host = String(trimmed[..<colon])
            return host.isEmpty ? nil : (host, port)
        }
        return (trimmed, defaultPort)
    }

    /// Step 1 ("Find -> Connect"): drives the real PAKE pairing handshake and populates Step 2 ("Compare") with 4 astronomy symbols + 6 digits.
    func startPairingWithInputHost(
        defaultPort: UInt16 = OrderedFallbackResolver.defaultPort,
        code: String? = nil,
        completion: ((Result<(ApprovedPeer, PairingVerification), Error>) -> Void)? = nil
    ) {
        guard let (host, port) = Self.parseHostAndPort(crossNetPeerAddressInput, defaultPort: defaultPort) else {
            crossNetStatusMessage = "Enter a Mac address to pair"
            objectWillChange.send()
            return
        }
        let typed = pairingCodeInput.filter(\.isNumber)
        let pairingCode = (code ?? (typed.isEmpty ? "" : typed)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard pairingCode.count == 6 else {
            crossNetStatusMessage = "Enter the 6-digit pairing code shown on the other Mac"
            objectWillChange.send()
            return
        }
        crossNetStatusMessage = "Pairing with \(host):\(port)..."
        objectWillChange.send()
        nonisolated(unsafe) weak let weakSelf = self
        crossNetTransport.pairWithHost(host: host, port: port, code: pairingCode, autoApprove: false) { result in
            DispatchQueue.main.async {
                guard let self = weakSelf else { return }
                switch result {
                case .success(let (peer, sas)):
                    self.pendingPairedPeer = peer
                    self.pairingVerification = sas
                    self.pairingStepIndex = 2
                    self.crossNetStatusMessage = "Verify symbols & digits for \(peer.displayName)"
                case .failure(let err):
                    self.crossNetStatusMessage = "Pairing failed: \(err.localizedDescription)"
                }
                self.objectWillChange.send()
                completion?(result)
            }
        }
    }

    /// Step 3 ("They Match · Allow"): approves the verified peer into the allowlist and marks pairing complete.
    func approvePendingPairedPeer() {
        if var peer = pendingPairedPeer {
            if let existing = peerAllowlist.peer(for: peer.id) {
                if peer.lastLANAddress == nil { peer.lastLANAddress = existing.lastLANAddress }
                if peer.tailscaleAddress == nil { peer.tailscaleAddress = existing.tailscaleAddress }
            }
            peer.permission = pairingPermissionChoice
            peerPermissions[peer.id] = pairingPermissionChoice
            peerAllowlist.approve(peer)
            approvedPeers = peerAllowlist.allPeers()
            pendingPairedPeer = nil
            crossNetStatusMessage = "Approved \(peer.displayName)"
        }
        pairingStepIndex = 3
        objectWillChange.send()
    }

    /// Step 3 ("They Differ"): cancels pairing and ensures the peer is not trusted.
    func rejectPendingPairedPeer() {
        if let peer = pendingPairedPeer {
            crossNetTransport.revokeAndDisconnect(fingerprint: peer.id)
            approvedPeers = peerAllowlist.allPeers()
            pendingPairedPeer = nil
        }
        pairingStepIndex = 1
        crossNetStatusMessage = "Pairing cancelled — symbols differed"
        objectWillChange.send()
    }

    /// Revokes a peer from the allowlist AND immediately closes any live encrypted connection to that peer.
    func revokeApprovedPeer(_ fingerprint: String) {
        let bye = CoopEnvelope(
            kind: .bye,
            senderFingerprint: crossNetIdentity.fingerprint,
            sessionID: simulation.coopDeck.sessionID,
            sequence: UInt64(UInt64(max(0, Int(simulation.time.seconds))) + 1),
            statusNote: "revoked"
        )
        crossNetTransport.send(bye, to: fingerprint)
        crossNetTransport.revokeAndDisconnect(fingerprint: fingerprint)
        approvedPeers = peerAllowlist.allPeers()
        simulation.coopDeck.peers.removeAll { $0.id == fingerprint }
        crossNetPeerConnected = crossNetTransport.activeConnectionCount > 0
        crossNetLinkHealth = crossNetPeerConnected ? .synced : .reconnecting(secondsRemaining: 30)
        crossNetStatusMessage = "Revoked peer \(fingerprint)"
        objectWillChange.send()
    }

    /// Connects to an approved peer following the ordered fallback policy (LAN Bonjour/direct -> Tailscale direct -> Tailscale relayed) using real TCP probes.
    func connectCrossNetworkPeer(
        defaultPort: UInt16 = OrderedFallbackResolver.defaultPort,
        candidates overrideCandidates: [FallbackCandidate]? = nil,
        completion: ((Bool) -> Void)? = nil
    ) {
        let candidates: [FallbackCandidate]
        if let overrideCandidates {
            candidates = overrideCandidates
        } else {
            guard let (host, port) = Self.parseHostAndPort(crossNetPeerAddressInput, defaultPort: defaultPort) else {
                completion?(false)
                return
            }
            let saved = peerAllowlist.allPeers().first {
                $0.tailscaleAddress == host || $0.lastLANAddress == host || $0.displayName == host
            }
            let savedLAN = saved?.lastLANAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
            let enteredIsLAN = host.hasSuffix(".local") || host == "127.0.0.1" || host == "localhost" || Self.isIPv4LANAddress(host)
            if enteredIsLAN {
                candidates = [
                    FallbackCandidate(path: .lanDirect, host: host, port: port, timeoutSeconds: 1.5)
                ]
            } else if crossNetSettings.lanOnlyMode {
                if let savedLAN, !savedLAN.isEmpty {
                    candidates = [FallbackCandidate(path: .lanDirect, host: savedLAN, port: saved?.port ?? port, timeoutSeconds: 2.0)]
                } else {
                    crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
                    crossNetStatusMessage = "Blocked by LAN-only mode"
                    objectWillChange.send()
                    completion?(false)
                    return
                }
            } else {
                candidates = OrderedFallbackResolver.buildCandidates(
                    bonjourHost: nil,
                    lastLANAddress: (savedLAN?.isEmpty == false) ? savedLAN : nil,
                    tailscaleAddress: host,
                    port: port
                )
            }
        }

        crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
        crossNetStatusMessage = "Probing connection paths..."
        objectWillChange.send()

        nonisolated(unsafe) weak let weakSelf = self
        Task.detached {
            let (chosen, attempts) = await OrderedFallbackResolver.resolveTCP(candidates: candidates)
            await MainActor.run {
                guard let self = weakSelf else { return }
                self.crossNetFallbackLog = attempts
                guard let target = chosen else {
                    self.crossNetPeerConnected = false
                    self.crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
                    self.crossNetStatusMessage = "All fallback paths failed (\(attempts.count) tried)"
                    self.objectWillChange.send()
                    completion?(false)
                    return
                }
                nonisolated(unsafe) weak let innerSelf = self
                self.crossNetTransport.connectToApprovedHost(host: target.host, port: target.port, path: target.path) { result in
                    DispatchQueue.main.async {
                        guard let self = innerSelf else { return }
                        switch result {
                        case .success(let fp):
                            self.crossNetActivePath = target.path
                            self.crossNetPeerConnected = true
                            self.crossNetLinkHealth = .synced
                            self.crossNetStatusMessage = "Connected to \(fp) via \(target.path.label)"
                            self.objectWillChange.send()
                            completion?(true)
                        case .failure(let err):
                            self.crossNetPeerConnected = false
                            self.crossNetLinkHealth = .reconnecting(secondsRemaining: 30)
                            self.crossNetStatusMessage = "Connect failed: \(err.localizedDescription)"
                            self.objectWillChange.send()
                            completion?(false)
                        }
                    }
                }
            }
        }
    }

    func broadcastDirectorPreset(_ preset: DemoDirectorPreset) {
        launchDemoDirectorPreset(preset)
        let cue = SharedDirectorCue(
            preset: preset,
            startSimulationTime: simulation.time.seconds,
            isPaused: false,
            stepIndex: 0,
            resetCount: simulation.demoDirector.resetCount,
            followDirectorCamera: crossNetSettings.followDirectorCamera
        )
        lastDirectorCue = cue
        let env = CoopEnvelope(
            kind: .directorCue,
            senderFingerprint: crossNetIdentity.fingerprint,
            sessionID: simulation.coopDeck.sessionID,
            sequence: UInt64(UInt64(max(0, Int(simulation.time.seconds))) + 1),
            directorCue: cue
        )
        crossNetTransport.send(env)
        objectWillChange.send()
    }

    /// Computes the current simulation Sol (days since 2549-01-01 00:00 UTC, 1-indexed).
    func currentSimulationSol() -> Int {
        let epoch2549 = SimulationTime(year: 2549, month: 1, day: 1).seconds
        return max(1, Int(floor((simulation.time.seconds - epoch2549) / 86_400.0)) + 1)
    }

    /// Formats a real crew summary from live peers (or local callsign when solo).
    func currentCrewSummary() -> String {
        let names = simulation.coopDeck.peers.map(\.callsign).filter { !$0.isEmpty }
        if !names.isEmpty { return names.joined(separator: " + ") }
        return simulation.coopDeck.localCallsign
    }

    /// Formats a real location summary from the ship's reference body, surface state, and altitude.
    func currentLocationSummary() -> String {
        let body = simulation.ship.reference
        if simulation.surface.isLanded {
            return "\(body.name) Surface"
        }
        let altKm = max(0, simulation.altitude)
        if altKm >= 10_000 {
            return String(format: "%@ · %.2f Mm orbit", body.name, altKm / 1000.0)
        } else {
            return String(format: "%@ · %.0f km orbit", body.name, altKm)
        }
    }

    func selectChallenge(_ id: CoopChallengeID) {
        challengeEngine.start(id)
        objectWillChange.send()
    }

    func advanceActiveChallengeStep() {
        let active = challengeEngine.activeChallenge
        let done = challengeEngine.progressByID[active]?.completedSteps ?? []
        if let next = active.steps.first(where: { !done.contains($0) }) {
            challengeEngine.completeStep(next, for: active)
            if challengeEngine.progressByID[active]?.isCompleted == true {
                let entry = FlightLogEntry(
                    title: "Completed \(active.title)",
                    location: currentLocationSummary(),
                    simulationSol: currentSimulationSol(),
                    crewSummary: currentCrewSummary()
                )
                flightLogStore.record(entry)
                flightLogEntries.insert(entry, at: 0)
            }
        }
        objectWillChange.send()
    }

    func selectGuidedChapter(_ chapter: GuidedTourChapter) {
        guidedTour.activeChapter = chapter
        guidedTour.elapsedSeconds = 0
        launchDemoDirectorPreset(chapter.demoPreset)
        showsDemoDirectorPanel = false
        showsGuidedTourPanel = true
        objectWillChange.send()
    }

    func jumpToSolarSystemEvent(_ event: SolarSystemSkyEvent) {
        simulation.issue(.jump(event.time))
        sync()
        objectWillChange.send()
    }

    func saveFlightPostcard() {
        let body = simulation.ship.reference
        let entry = FlightLogEntry(
            title: "Postcard saved · \(body.name)",
            location: currentLocationSummary(),
            simulationSol: currentSimulationSol(),
            crewSummary: currentCrewSummary()
        )
        flightLogStore.record(entry)
        flightLogEntries.insert(entry, at: 0)
        objectWillChange.send()
    }

    /// Deterministic preview staging for Retina Light/Dark captures of 1.15.0 screens (zero hardcoded real hostnames/IPs).
    func stage115LobbyPreview() {
        clear115Panels()
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        showsJovianEventsPanel = false
        simulation.coopDeck.mode = .syncedLAN
        simulation.coopDeck.sessionID = "MERIDIAN-EVENING"
        simulation.coopDeck.peers = [
            CoopPeerInfo(id: "local-helm", callsign: "This Mac · ISV Meridian", role: .pilot, isLocal: true, pingMs: 0, lastTick: 1420),
            CoopPeerInfo(id: "peer-explorer", callsign: "Demo · Explorer-Mac", role: .astrogator, isLocal: false, pingMs: 46, lastTick: 1420),
            CoopPeerInfo(id: "peer-nova", callsign: "Nova-MacBook", role: .wingman, isLocal: false, pingMs: 2, lastTick: 1420)
        ]
        crossNetLinkHealth = .synced
        crossNetActivePath = .tailscaleDirect
        crossNetPeerAddressInput = "explorer-mac.tailnet-example.ts.net"
        crossNetRTTMs = 46
        crossNetJitterMs = 4
        simulation.demoDirector.activate(.jovianSystem)
        showsCrossNetLobbyPanel = true
        objectWillChange.send()
    }

    func stage115PairingPreview() {
        clear115Panels()
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        showsJovianEventsPanel = false
        pairingCodeDisplay = "482915"
        pairingSecondsRemaining = 102
        pairingStepIndex = 2
        pairingVerification = PairingVerification(symbols: ["Orbit", "Moon", "Star", "Comet"], number: "48 29 15")
        approvedPeers = [
            ApprovedPeer(id: "7C2A · 91F0 · 4B6D", displayName: "Demo · Explorer-Mac", signingPublicKey: Data(), agreementPublicKey: Data(), tailscaleAddress: "explorer-mac.tailnet-example.ts.net", lastPath: .tailscaleDirect),
            ApprovedPeer(id: "A913 · 0E77 · C25B", displayName: "Nova-MacBook", signingPublicKey: Data(), agreementPublicKey: Data(), lastLANAddress: "192.0.2.15", lastPath: .lanBonjour),
            ApprovedPeer(id: "5F80 · D3A1 · 62E9", displayName: "Hangar-Mini", signingPublicKey: Data(), agreementPublicKey: Data(), tailscaleAddress: "hangar-mini.tailnet-example.ts.net", lastPath: .tailscaleRelayed)
        ]
        showsPeerPairingPanel = true
        objectWillChange.send()
    }

    func stage115ChallengesPreview() {
        clear115Panels()
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        showsJovianEventsPanel = false
        challengeEngine = CoopChallengeEngine()
        for s in CoopChallengeID.ringEscort.steps { challengeEngine.completeStep(s, for: .ringEscort) }
        for s in CoopChallengeID.europaPlumeSurvey.steps { challengeEngine.completeStep(s, for: .europaPlumeSurvey) }
        challengeEngine.start(.meridianDockRendezvous)
        challengeEngine.completeStep("Rendezvous burn", for: .meridianDockRendezvous)
        challengeEngine.completeStep("Approach corridor", for: .meridianDockRendezvous)
        showsCoopChallengesPanel = true
        objectWillChange.send()
    }

    func stage115GuidedTourPreview() {
        clear115Panels()
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        showsJovianEventsPanel = false
        guidedTour = GuidedTourState()
        guidedTour.activeChapter = .jovianSystem
        solarSystemEvents = SkyEventsCalendar.upcomingEvents(after: simulation.time, limit: 6)
        flightLogEntries = [
            FlightLogEntry(title: "First landing on Europa", location: "Conamara Cryo-Post", simulationSol: 201, crewSummary: "ISV Meridian"),
            FlightLogEntry(title: "Docked at Meridian Dock", location: "Low Earth Orbit", simulationSol: 209, crewSummary: "Demo · Meridian + Explorer-Mac"),
            FlightLogEntry(title: "Io shadow transit watched", location: "Jovian System", simulationSol: 214, crewSummary: "Demo · Meridian + Explorer-Mac"),
            FlightLogEntry(title: "Saturn ring skim, wingman", location: "Saturn B-Ring", simulationSol: 214, crewSummary: "Meridian + Nova-MacBook")
        ]
        saveFlightPostcard()
        showsGuidedTourPanel = true
        objectWillChange.send()
    }

    static func isIPv4LANAddress(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return false }
        return host.hasPrefix("10.") || host.hasPrefix("192.168.") || host.hasPrefix("127.") || host.hasPrefix("169.254.")
    }

    func permission(for fingerprint: String) -> String {
        if let stored = peerPermissions[fingerprint] { return stored }
        return peerAllowlist.peer(for: fingerprint)?.permission ?? "Crew & Director"
    }

    func receiveDirectorCue(_ cue: SharedDirectorCue, from fingerprint: String) {
        switch permission(for: fingerprint) {
        case "Demo Viewer":
            crossNetStatusMessage = "Ignored director cue from a Demo Viewer"
        case "Ask Each Time":
            pendingDirectorCue = cue
            pendingDirectorCueFrom = fingerprint
            crossNetStatusMessage = "Director cue waiting for approval"
        default:
            applyDirectorCue(cue)
        }
    }

    func applyDirectorCue(_ cue: SharedDirectorCue) {
        lastDirectorCue = cue
        simulation.demoDirector.activate(cue.preset)
        launchDemoDirectorPreset(cue.preset)
        crossNetStatusMessage = "Synced director cue: \(cue.preset.title)"
    }

    func acceptPendingDirectorCue() {
        guard let cue = pendingDirectorCue else { return }
        applyDirectorCue(cue)
        pendingDirectorCue = nil
        pendingDirectorCueFrom = nil
        objectWillChange.send()
    }

    func declinePendingDirectorCue() {
        pendingDirectorCue = nil
        pendingDirectorCueFrom = nil
        crossNetStatusMessage = "Director cue declined"
        objectWillChange.send()
    }

    func broadcastExpeditionCue(_ cue: ExpeditionSyncCue) {
        lastExpeditionCue = cue
        let env = CoopEnvelope(
            kind: .expeditionCue,
            senderFingerprint: crossNetIdentity.fingerprint,
            sessionID: simulation.coopDeck.sessionID,
            sequence: UInt64(max(0, Int(simulation.time.seconds))),
            expeditionCue: cue
        )
        crossNetTransport.send(env)
        objectWillChange.send()
    }

    func receiveExpeditionCue(_ cue: ExpeditionSyncCue, from peerFingerprint: String) {
        lastExpeditionCue = cue
        switch cue.action {
        case "start":
            startExpedition(cue.expeditionID, asCoopViewer: true)
        case "complete":
            if expeditionSession.active?.id == cue.expeditionID {
                finishActiveExpedition()
            }
        case "exit":
            if expeditionSession.active?.id == cue.expeditionID {
                exitExpedition()
            }
        default:
            break
        }
        objectWillChange.send()
    }
}
