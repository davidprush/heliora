import HelioraCore
import HelioraMetal
import simd
import SwiftUI

// MARK: - AppModel Phase B Actions: Multi-Mac LAN Co-Op (Non-Combat) & Demo Director (1.13.0)

public extension AppModel {
    /// Clears other overlay panels before staging a Co-Op or Demo Director hero view.
    private func clearPhaseBOverlays() {
        showsOrbitToSurfacePanel = false
        showsTritonOuterPanel = false
        showsInterstellarCometPanel = false
        showsContractPanel = false
        showsFlightReplayBar = false
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        showsJovianEventsPanel = false
        activeJovianViewMode = nil
        showsSpectralDrawer = false
        showsStationBuilder = false
        showsEVAPanel = false
        showsRendezvousPanel = false
        showsSurfaceOutpostPanel = false
        showsAutopilotTourHUD = false
        showsCinemaPanel = false
        showsTelemetryLab = false
        activeShowcasePreset = nil
        simulation.eva.isActive = false
        simulation.rendezvousSolution = nil
        simulation.cinemaMode.isActive = false
        simulation.flightReplay.isActive = false
        simulation.orbitToSurface.stop()
        simulation.coopDeck.wingmanFormation = false
    }

    /// Starts advertising a local-network Bonjour _heliora-coop._tcp session (zero hardcoded hostnames/IPs).
    func startLANCoopHost() {
        simulation.coopDeck.mode = .hostingLAN
        simulation.coopDeck.statusSummary = "Hosting Bonjour \(CoopFlightDeckState.bonjourServiceType)"
        lanCoopTransport.startHosting(sessionName: simulation.coopDeck.sessionID)
        objectWillChange.send()
        sync()
    }

    /// Scans local network for Bonjour _heliora-coop._tcp sessions with automatic solo offline fallback.
    func startLANCoopJoin() {
        simulation.coopDeck.mode = .browsingLAN
        simulation.coopDeck.statusSummary = "Scanning Bonjour \(CoopFlightDeckState.bonjourServiceType)"
        lanCoopTransport.startBrowsing()
        objectWillChange.send()
        sync()
    }

    /// Cleanly disconnects LAN transport and enters Solo Offline mode.
    func switchToSoloOffline() {
        lanCoopTransport.stop()
        simulation.coopDeck.enterSoloOffline()
        objectWillChange.send()
        sync()
    }

    /// Changes local crew role in the non-combat Multi-Mac LAN Co-Op flight deck.
    func selectCoopRole(_ role: CoopRole) {
        simulation.coopDeck.setLocalRole(role)
        if role == .wingman { simulation.coopDeck.wingmanFormation = true }
        objectWillChange.send()
        sync()
    }

    /// Toggles allied ISV Meridian wingman formation flight.
    func toggleWingmanFormation() {
        simulation.coopDeck.wingmanFormation.toggle()
        objectWillChange.send()
        sync()
    }

    /// Stages the Multi-Mac LAN Co-Op Flight Deck + Sunlit Earth-Orbit Wingman Formation showcase.
    func stageLANCoopShowcase() {
        clearPhaseBOverlays()
        tab = .flight
        simulation.setTime(.campaignStart)

        let earth = Catalog.body(.earth)
        let ePos = simulation.ephemeris[.earth].position
        let sunDir = (-ePos).normalizedOrZero
        let pole = earth.orientation(at: simulation.time).act([0, 0, 1]).normalizedOrZero
        let east = pole.cross(sunDir).normalizedOrZero
        let north = sunDir.cross(east).normalizedOrZero

        // Place lead ISV Meridian in sunlit LEO over Earth's sapphire horizon, with allied wingman ISV Horizon in echelon!
        let radial = (sunDir * 0.72 + east * 0.45 + north * 0.40).normalizedOrZero
        let localPos = radial * (earth.radius + 540.0)
        let tangent = (east * 0.85 - sunDir * 0.42 + north * 0.18).normalizedOrZero

        var ship = simulation.ship
        ship.reference = .earth
        ship.local = StateVector(position: localPos, velocity: tangent * 7.62)
        ship.attitude = .looking(along: tangent, up: radial)
        ship.throttle = 0.42
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: .moon))
        simulation.setThrottle(0.42)

        simulation.coopDeck.stageSyncedWingmanDemo(tick: 1_240)
        _ = simulation.coopDeck.buildFrame(
            simulationTime: simulation.time.seconds,
            referenceBody: .earth,
            shipPosition: localPos,
            shipVelocity: tangent * 7.62,
            throttle: 0.42,
            evaActive: false,
            roverDeployed: false
        )

        flightCamera = CameraRig(preset: .flyby, yaw: 0.35, pitch: 0.15, distance: 118, fieldOfView: 52)
        let centre = simulation.shipState.position
        let right = tangent.cross(radial).normalizedOrZero
        // Position camera aft-starboard & slightly above so BOTH lead ISV Meridian AND port-echelon wingman ISV Horizon shine over Earth!
        let camPos = centre - tangent * 0.108 + right * 0.056 + radial * 0.028
        let lookTarget = centre + tangent * 0.012 - right * 0.022 - radial * 0.008
        stillPose = CameraPose(position: camPos, forward: (lookTarget - camPos).normalizedOrZero, up: radial, fieldOfView: 52, near: 0.002)

        showsCoopPanel = true
        objectWillChange.send()
        sync()
    }

    /// Launches one of the 4 one-click Demo Director presets with crisp HUD narration card & instant reset.
    func launchDemoDirectorPreset(_ preset: DemoDirectorPreset) {
        clearPhaseBOverlays()
        simulation.demoDirector.activate(preset)

        switch preset {
        case .saturnRingSkim:
            launchShowcasePreset(.saturnEclipseCME)
            activeShowcasePreset = nil
            showsDemoDirectorPanel = true
        case .europaPlumeRover:
            stageSurfaceOutpostShowcase(.europa)
            showsSurfaceOutpostPanel = false
            showsDemoDirectorPanel = true
        case .zeroGStationDocking:
            stageModularStationShowcase()
            showsStationBuilder = false
            showsDocking = false
            showsDemoDirectorPanel = true
        case .marsAerocaptureDescent:
            stageOrbitToSurfaceShowcase(.mars, phase: .atmosphericEntry)
            showsOrbitToSurfacePanel = true
            showsDemoDirectorPanel = true
        case .jovianSystem:
            stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
            showsDemoDirectorPanel = true
        }

        objectWillChange.send()
        sync()
    }

    /// Restores the active Demo Director preset to its exact deterministic starting frame.
    func resetDemoDirectorPreset() {
        let preset = simulation.demoDirector.activePreset
        simulation.demoDirector.resetCurrent()
        launchDemoDirectorPreset(preset)
    }
}

// MARK: - Blurred-Glass Multi-Mac LAN Co-Op Panel (Non-Combat, Dark & Light)

struct CoopFlightDeckPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let coop = model.simulation.coopDeck

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Multi-Mac LAN Co-Op")
                Spacer(minLength: 4)
                Text(coop.mode.title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(coop.mode == .syncedLAN ? Theme.green : Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((coop.mode == .syncedLAN ? Theme.green : Theme.ice).opacity(0.16), in: Capsule())
            }

            Text(coop.statusSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            // Host / Join / Solo mode switcher
            HStack(spacing: 5) {
                modeBtn("Host LAN", on: coop.mode == .hostingLAN) { model.startLANCoopHost() }
                modeBtn("Join LAN", on: coop.mode == .browsingLAN) { model.startLANCoopJoin() }
                modeBtn("Solo", on: coop.mode == .soloOffline) { model.switchToSoloOffline() }
                Spacer(minLength: 2)
                Button { model.toggleWingmanFormation() } label: {
                    Text(coop.wingmanFormation ? "Wingman On" : "Wingman")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(coop.wingmanFormation ? Color.white : .primary)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(coop.wingmanFormation ? Theme.green.opacity(0.85) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }

            Divider()

            // Crew Role Picker (non-combat)
            Caption("Crew Role")
            HStack(spacing: 4) {
                ForEach(CoopRole.allCases) { role in
                    let active = role == coop.localRole
                    Button { model.selectCoopRole(role) } label: {
                        Text(role.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? Color.white : .primary)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(active ? Theme.accent.opacity(0.88) : Color.primary.opacity(0.09), in: Capsule())
                            .lineLimit(1)
                    }.buttonStyle(.plain)
                }
            }

            // Synced Crew & Wingman Roster
            VStack(alignment: .leading, spacing: 4) {
                ForEach(coop.peers) { peer in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(peer.isLocal ? Theme.ice : Theme.green)
                            .frame(width: 6, height: 6)
                        Text(peer.callsign)
                            .font(.system(size: 11, weight: peer.isLocal ? .bold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(peer.role.title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.gold)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Theme.gold.opacity(0.14), in: Capsule())
                        Spacer(minLength: 4)
                        Text(peer.isLocal ? "Local" : String(format: "%.1f ms", peer.pingMs))
                            .font(.system(size: 10, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                Text("Tick #\(coop.lastSyncTick)")
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(String(format: "CRC %08llX", coop.lastChecksum & 0xFFFF_FFFF))
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ice)
            }
        }
        .hudCard()
    }

    private func modeBtn(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(on ? Color.white : .primary)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(on ? Theme.accent.opacity(0.88) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                .lineLimit(1)
        }.buttonStyle(.plain)
    }
}

// MARK: - Blurred-Glass Demo Director Narration Card & Instant Reset (Dark & Light)

struct DemoDirectorPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let dir = model.simulation.demoDirector
        let preset = dir.activePreset

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Demo Director")
                Spacer(minLength: 4)
                Text(preset.badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.gold.opacity(0.16), in: Capsule())
                    .lineLimit(1)
            }

            Text(preset.narrationHeadline)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Text(preset.narrationBody)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 5) {
                ForEach(preset.highlights, id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.ice)
                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                        .background(Theme.ice.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                }
            }

            Divider()

            // 2x2 One-Click Preset Grid (100% untruncated)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                ForEach(DemoDirectorPreset.allCases) { p in
                    let active = p == preset
                    Button { model.launchDemoDirectorPreset(p) } label: {
                        Text(p.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? Color.white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 6).padding(.vertical, 5)
                            .background(active ? Theme.accent.opacity(0.88) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                            .lineLimit(1)
                    }.buttonStyle(.plain)
                }
            }

            HStack {
                Text("Deterministic Showcase")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button { model.resetDemoDirectorPreset() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.gold.opacity(0.88), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
        }
        .hudCard()
    }
}
