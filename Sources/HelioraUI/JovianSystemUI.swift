import HelioraCore
import HelioraMetal
import SwiftUI

// MARK: - AppModel 1.14.0 Actions: Jovian System Realism & Performance Telemetry

public extension AppModel {
    /// Stages the Heliora 1.14.0 Jovian System showcase with real ephemeris geometry, context-aware Jovian HUD, and upcoming events.
    func stageJovianShowcase(mode: JovianViewMode = .auroraAndGRS, showHUD: Bool = true) {
        tab = .flight
        activeShowcasePreset = nil
        showsSpectralDrawer = false
        showsStationBuilder = false
        showsEVAPanel = false
        showsRendezvousPanel = false
        showsSurfaceOutpostPanel = false
        showsAutopilotTourHUD = false
        showsCinemaPanel = false
        showsTelemetryLab = false
        showsOrbitToSurfacePanel = false
        showsTritonOuterPanel = false
        showsInterstellarCometPanel = false
        showsContractPanel = false
        showsFlightReplayBar = false
        showsCoopPanel = false
        showsDemoDirectorPanel = false
        simulation.cinemaMode.isActive = false
        simulation.flightReplay.isActive = false
        simulation.orbitToSurface.stop()

        let baseTime = SimulationTime.campaignStart
        upcomingJovianEvents = JovianSystem.upcomingEvents(after: baseTime, limit: 8, spanDays: 14.0)

        let targetBody: BodyID
        switch mode {
        case .auroraAndGRS:
            // Scan one System III rotation (9h 55m 29.7s) to place the Great Red Spot (lon 2.2 rad, lat -22° S) prominently on the sunlit camera-facing disk.
            let jup = Catalog.body(.jupiter)
            let sky0 = EphemerisSnapshot(time: baseTime)
            let sunDir = (-sky0[.jupiter].position).normalizedOrZero
            let jPole = jup.orientation(at: baseTime).act(Vec3(0, 0, 1)).normalizedOrZero
            let right = jPole.cross(sunDir).normalizedOrZero
            let camDir = (sunDir * 0.70 + right * 0.69 + jPole * 0.16).normalizedOrZero
            let idealDir = (sunDir * 0.45 + camDir * 0.55).normalizedOrZero
            let grsLocal = Vec3(cos(2.2) * cos(-0.384), sin(2.2) * cos(-0.384), sin(-0.384))
            var bestT = baseTime.seconds
            var bestDot = -2.0
            for step in 0..<180 {
                let t = baseTime.seconds + Double(step) * (9.92492 * 3600.0 / 180.0)
                let grsWorld = jup.orientation(at: SimulationTime(seconds: t)).act(grsLocal).normalizedOrZero
                let score = grsWorld.dot(idealDir)
                if score > bestDot { bestDot = score; bestT = t }
            }
            jovianShowcaseTime = SimulationTime(seconds: bestT)
            targetBody = .jupiter
        case .faintRingBacklit:
            jovianShowcaseTime = SimulationTime(seconds: baseTime.seconds + 4.5 * 3600.0)
            targetBody = .jupiter
        case .galileanMoons:
            jovianShowcaseTime = SimulationTime(seconds: baseTime.seconds + 8.0 * 3600.0)
            targetBody = .europa
        case .shadowTransit:
            if let ev = JovianSystem.nextShadowTransit(moon: .io, after: baseTime) {
                jovianShowcaseTime = ev.time
            } else {
                jovianShowcaseTime = baseTime
            }
            targetBody = .io
        case .ioPlasmaTorus:
            jovianShowcaseTime = SimulationTime(seconds: baseTime.seconds + 11.4 * 3600.0)
            targetBody = .io
        }

        // Sync simulation clock, ship orbital reference, and target so Clock, Telescope, ISV Meridian, and Orbit panels reflect Jovian System context.
        _ = simulation.issue(.jump(jovianShowcaseTime))
        _ = simulation.issue(.place(.jupiter, altitude: 420_000))
        _ = simulation.issue(.target(targetBody))
        selected = targetBody

        activeJovianViewMode = mode
        showsJovianEventsPanel = showHUD
        objectWillChange.send()
        sync()
    }

    /// Jumps directly to an upcoming Jovian phenomenon (transit, shadow transit, eclipse, or occultation).
    func jumpToJovianEvent(_ event: JovianSystem.JovianEvent) {
        jovianShowcaseTime = event.time
        _ = simulation.issue(.jump(event.time))
        _ = simulation.issue(.place(.jupiter, altitude: 420_000))
        _ = simulation.issue(.target(event.moon))
        selected = event.moon
        switch event.kind {
        case .shadowTransit, .transit:
            activeJovianViewMode = .shadowTransit
        case .eclipse, .occultation:
            activeJovianViewMode = .ioPlasmaTorus
        }
        showsJovianEventsPanel = true
        objectWillChange.send()
        sync()
    }

    /// Stages the Jovian System with the live Metal/MLX & M1 Performance Telemetry Lab overlay (no leftover station dock panel).
    func stagePerformanceTelemetryShowcase() {
        stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
        showsStationBuilder = false
        showsDocking = false
        solveOrbitalRendezvous(station: .meridianDock, phaseAngleDeg: 14.5)
        refreshSpectralScan(for: .jupiter)
        showsTelemetryLab = true
        objectWillChange.send()
        sync()
    }

    /// Leaves the dedicated Jovian System view and returns to normal Flight Deck control.
    func exitJovianShowcase() {
        activeJovianViewMode = nil
        showsJovianEventsPanel = false
        objectWillChange.send()
        sync()
    }
}

// MARK: - Blurred-Glass Jovian System & Upcoming Events HUD (Dark & Light)

struct JovianSystemHUDPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let res = JovianSystem.laplaceResonance(at: model.jovianShowcaseTime)
        let activeMode = model.activeJovianViewMode ?? .auroraAndGRS

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Caption("Jovian System · 2549")
                Spacer(minLength: 4)
                Text(activeMode.title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.ice)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.ice.opacity(0.16), in: Capsule())
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(JovianViewMode.allCases) { mode in
                    let selected = activeMode == mode
                    Button {
                        model.stageJovianShowcase(mode: mode, showHUD: true)
                    } label: {
                        Text(shortTitle(mode))
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .foregroundStyle(selected ? .white : .primary)
                            .background(selected ? Theme.accent : Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Row("Jupiter Rotation", String(format: "%.3f h (Sys III)", JovianSystem.jupiterRotationPeriodHours), tint: Theme.gold)
                Row("Io Plasma Torus", String(format: "%.1f° tilt · %.2f Rⱼ", JovianSystem.ioTorusTiltDegrees, JovianSystem.ioTorusPeakRadii), tint: Theme.ice)
                Row("Laplace 1:2:4", String(format: "1 : %.2f : %.2f (%.1f°)", res.europaToIoRatio, res.ganymedeToIoRatio, res.laplaceAngleDeg), tint: Theme.green)
            }

            Divider()

            Text("Upcoming Jovian Events")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.upcomingJovianEvents.prefix(5)) { ev in
                    Button {
                        model.jumpToJovianEvent(ev)
                    } label: {
                        HStack(spacing: 6) {
                            Text(ev.moon.name)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Theme.gold)
                                .frame(width: 62, alignment: .leading)
                                .lineLimit(1)
                            Text(kindLabel(ev.kind))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(String(format: "%.0f min", ev.durationMinutes))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                ActionButton("M1 Telemetry", icon: "gauge.with.dots.needle.67percent") {
                    model.stagePerformanceTelemetryShowcase()
                }
                ActionButton("Flight Deck", icon: "xmark") {
                    model.exitJovianShowcase()
                }
            }
        }
        .hudCard()
    }

    private func kindLabel(_ kind: JovianSystem.JovianEvent.Kind) -> String {
        switch kind {
        case .shadowTransit: return "Shadow Transit"
        case .transit: return "Disk Transit"
        case .eclipse: return "Eclipse"
        case .occultation: return "Occultation"
        }
    }

    private func shortTitle(_ mode: JovianViewMode) -> String {
        switch mode {
        case .auroraAndGRS: return "GRS"
        case .faintRingBacklit: return "Ring"
        case .galileanMoons: return "Moons"
        case .shadowTransit: return "Transit"
        case .ioPlasmaTorus: return "Torus"
        }
    }
}
