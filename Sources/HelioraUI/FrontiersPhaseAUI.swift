import HelioraCore
import HelioraMetal
import simd
import SwiftUI

// MARK: - AppModel 1.13.0 Phase A Actions: Orbit-to-Surface, Outer System, Interstellar Comet & Flight Replay

public extension AppModel {
    /// Clears other Phase A overlay flags so hero scenes never clutter or overlap.
    private func clearPhaseAPanels() {
        showsOrbitToSurfacePanel = false
        showsTritonOuterPanel = false
        showsInterstellarCometPanel = false
        showsContractPanel = false
        showsFlightReplayBar = false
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
    }

    /// Starts or stages unbroken orbit-to-surface aerobraking & powered descent for Mars, Titan, Luna, or Europa.
    func stageOrbitToSurfaceShowcase(_ world: DescentWorld = .mars, phase: OrbitToSurfacePhase = .atmosphericEntry) {
        clearPhaseAPanels()
        tab = .flight
        simulation.setTime(.campaignStart)
        simulation.orbitToSurface.stage(world: world, phase: phase)
        let body = Catalog.body(world.bodyID)
        let bPos = simulation.ephemeris[world.bodyID].position
        let sunDir = (-bPos).normalizedOrZero
        let pole = body.orientation(at: simulation.time).act([0, 0, 1]).normalizedOrZero
        let east = pole.cross(sunDir).normalizedOrZero
        let north = sunDir.cross(east).normalizedOrZero

        // Place ISV Meridian over the sunlit atmospheric limb pitching forward along its entry vector.
        let radial = (sunDir * 0.78 + east * 0.42 + north * 0.36).normalizedOrZero
        let altKm = max(24.0, simulation.orbitToSurface.telemetry.altitudeKm)
        let localPos = radial * (body.radius + altKm)
        let tangent = (east * 0.86 - sunDir * 0.38 - radial * 0.24).normalizedOrZero
        let speedKmS = max(0.8, hypot(simulation.orbitToSurface.telemetry.horizontalVelocityMs, simulation.orbitToSurface.telemetry.verticalVelocityMs) / 1000.0)

        var ship = simulation.ship
        ship.reference = world.bodyID
        ship.local = StateVector(position: localPos, velocity: tangent * speedKmS)
        ship.attitude = .looking(along: tangent, up: radial)
        ship.throttle = simulation.orbitToSurface.telemetry.retroThrottle
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: world.bodyID))
        simulation.setThrottle(simulation.orbitToSurface.telemetry.retroThrottle)
        simulation.orbitToSurface.stage(world: world, phase: phase)

        flightCamera = CameraRig(preset: .flyby, yaw: 0.45, pitch: 0.16, distance: 120, fieldOfView: 52)
        let centre = simulation.shipState.position
        let right = tangent.cross(radial).normalizedOrZero
        // Position camera aft-port & slightly above so the glowing bow plasma sheath & Martian sunlit limb fill the frame.
        let camPos = centre - tangent * 0.105 + right * 0.058 + radial * 0.026
        let camFwd = ((centre + tangent * 0.012 - radial * 0.018) - camPos).normalizedOrZero
        stillPose = CameraPose(position: camPos, forward: camFwd, up: radial, fieldOfView: 52, near: 0.002)

        showsOrbitToSurfacePanel = true
        objectWillChange.send()
        sync()
    }

    /// Advances the active orbit-to-surface descent to the next phase.
    func stepOrbitToSurfacePhase() {
        guard simulation.orbitToSurface.isActive else { return }
        simulation.orbitToSurface.advancePhase()
        objectWillChange.send()
        sync()
    }

    /// Frames Triton's backlit nitrogen cryo-geysers with Neptune's deep azure disk and faint tilted rings looming behind.
    func stageUranusNeptuneTritonShowcase() {
        clearPhaseAPanels()
        tab = .flight
        simulation.setTime(.campaignStart)

        let triton = Catalog.body(.triton)
        let tPos = simulation.ephemeris[.triton].position
        let nPos = simulation.ephemeris[.neptune].position
        let toNeptune = (nPos - tPos).normalizedOrZero
        let sunDir = (-tPos).normalizedOrZero
        let pole = triton.orientation(at: simulation.time).act([0, 0, 1]).normalizedOrZero
        let side = toNeptune.cross(pole).normalizedOrZero

        // Place ship on the side of Triton opposite Neptune, offset slightly south so Triton's south polar cryo-geysers
        // catch the Sun in the foreground while Neptune's azure disk + Adams/Le Verrier rings sit directly behind!
        let shipOffset = (-toNeptune * 4.2 + side * 1.15 - pole * 0.85).normalizedOrZero * (triton.radius * 4.1)
        let tang = pole.cross(shipOffset.normalizedOrZero).normalizedOrZero

        var ship = simulation.ship
        ship.reference = .triton
        ship.local = StateVector(position: shipOffset, velocity: tang * 0.55)
        ship.attitude = .looking(along: (toNeptune * 0.72 + side * 0.55 + pole * 0.18).normalizedOrZero, up: pole)
        ship.throttle = 0.22
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: .neptune))
        simulation.setThrottle(0.22)

        flightCamera = CameraRig(preset: .flyby, yaw: 0.3, pitch: 0.1, distance: 120, fieldOfView: 48)
        let centre = simulation.shipState.position
        let lookTarget = tPos + toNeptune * (triton.radius * 0.9) - pole * (triton.radius * 0.32)
        let lookDir = (lookTarget - centre).normalizedOrZero
        let camRight = lookDir.cross(pole).normalizedOrZero
        let camUp = camRight.cross(lookDir).normalizedOrZero
        let camPos = centre - lookDir * 0.095 - camRight * 0.032 + camUp * 0.012
        stillPose = CameraPose(position: camPos, forward: (lookTarget - camPos).normalizedOrZero, up: camUp, fieldOfView: 48, near: 0.002)
        _ = sunDir

        showsTritonOuterPanel = true
        objectWillChange.send()
        sync()
    }

    /// Quick-jump to Uranus's 97.8° extreme-tilt backlit ring system & cyan-aquamarine methane atmosphere.
    func stageUranusTiltedRingsShowcase() {
        clearPhaseAPanels()
        tab = .flight
        simulation.setTime(.campaignStart)
        let uranus = Catalog.body(.uranus)
        let uPos = simulation.ephemeris[.uranus].position
        let sunDir = (-uPos).normalizedOrZero
        let pole = uranus.orientation(at: simulation.time).act([0, 0, 1]).normalizedOrZero
        let side = sunDir.cross(pole).normalizedOrZero

        let vantage = (sunDir * 0.62 + side * 0.58 + pole * 0.52).normalizedOrZero
        let localPos = vantage * (uranus.radius * 4.4)
        let tang = pole.cross(vantage).normalizedOrZero

        var ship = simulation.ship
        ship.reference = .uranus
        ship.local = StateVector(position: localPos, velocity: tang * 4.8)
        ship.attitude = .looking(along: tang, up: pole)
        ship.throttle = 0.20
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: .uranus))
        simulation.setThrottle(0.20)

        let centre = simulation.shipState.position
        let lookDir = (uPos - centre).normalizedOrZero
        let camRight = lookDir.cross(Vec3(0, 0, 1)).normalizedOrZero
        let camUp = camRight.cross(lookDir).normalizedOrZero
        stillPose = CameraPose(position: centre - lookDir * 0.09 - camRight * 0.03, forward: lookDir, up: camUp, fieldOfView: 48, near: 0.002)

        showsTritonOuterPanel = true
        objectWillChange.send()
        sync()
    }

    /// Stages the hyperbolic interstellar comet 2I/2549 Borealis (e = 1.62) close-approach flyby.
    func stageInterstellarCometShowcase() {
        clearPhaseAPanels()
        tab = .flight
        let comet = InterstellarComet.borealis2549
        let flybyTime = comet.perihelionTime
        simulation.setTime(flybyTime)
        let cState = comet.state(at: flybyTime)
        let tails = comet.tails(at: flybyTime)
        let ionDir = tails.ion.normalizedOrZero
        let dustDir = tails.dustPosition(0.6).normalizedOrZero
        let planeNormal = ionDir.cross(dustDir).normalizedOrZero
        let sideDir = planeNormal.cross(ionDir).normalizedOrZero

        let tailMid = ionDir * 1_650_000.0 + dustDir * 520_000.0
        let shipPos = cState.position + planeNormal * 4_100_000.0 + tailMid * 0.50 - sideDir * 720_000.0
        let lookToTail = (cState.position + tailMid * 0.40 - shipPos).normalizedOrZero
        let camUp = (sideDir - lookToTail * sideDir.dot(lookToTail)).normalizedOrZero
        let camRight = lookToTail.cross(camUp).normalizedOrZero

        var ship = simulation.ship
        ship.reference = .sol
        ship.local = StateVector(position: shipPos, velocity: cState.velocity + camRight * 8.4)
        ship.attitude = .looking(along: (camRight * 0.70 + lookToTail * 0.58 + camUp * 0.18).normalizedOrZero, up: camUp)
        ship.throttle = 0.30
        simulation.restore(SavedFlight(time: flybyTime, ship: ship, target: .halley))
        simulation.setThrottle(0.30)

        flightCamera = CameraRig(preset: .flyby, yaw: 0.44, pitch: 0.14, distance: 136, fieldOfView: 52)
        let centre = simulation.shipState.position
        stillPose = CameraPose(
            position: centre - lookToTail * 0.115 - camRight * 0.036 + camUp * 0.016,
            forward: (lookToTail + camRight * 0.08 - camUp * 0.03).normalizedOrZero,
            up: camUp,
            fieldOfView: 52,
            near: 0.002
        )

        showsInterstellarCometPanel = true
        objectWillChange.send()
        sync()
    }

    /// Stages the scrubbable 3D flight-path replay + multi-leg contract HUD integrated with Cinema Mode (2.39:1 letterbox).
    func stageCinemaFlightReplayShowcase(world: DescentWorld = .mars) {
        clearPhaseAPanels()
        tab = .flight
        simulation.setTime(.campaignStart)

        let body = Catalog.body(world.bodyID)
        let bPos = simulation.ephemeris[world.bodyID].position
        let sunDir = (-bPos).normalizedOrZero

        simulation.missionContracts.select(.marsAerocaptureRescue)
        simulation.missionContracts.jumpToLeg(1)
        simulation.flightReplay.seedOrbitToSurfaceDemo(world: world, sunDirection: sunDir, initialScrub: 0.58)

        let sample = simulation.flightReplay.sample()!
        var ship = simulation.ship
        ship.reference = world.bodyID
        ship.local = StateVector(position: sample.localPosition, velocity: sample.forward * max(0.5, sample.speedKmS))
        ship.attitude = .looking(along: sample.forward, up: sample.up)
        ship.throttle = sample.throttle
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: world.bodyID))
        simulation.setThrottle(sample.throttle)
        // Re-seed replay after restore so keyframes remain active
        simulation.flightReplay.seedOrbitToSurfaceDemo(world: world, sunDirection: sunDir, initialScrub: 0.58)
        simulation.missionContracts.select(.marsAerocaptureRescue)
        simulation.missionContracts.jumpToLeg(1)

        // Enable Cinema Mode with crisp opaque 2.39:1 letterbox bars!
        enterCinemaMode(preset: .heroWide, cleanHUD: false, letterbox: true, exposureEV: 0.08, dofStrength: 0.16)
        showsCinemaPanel = false

        // Frame Mars's sunlit hemisphere and the entire glowing 3D trajectory ribbon cleanly inside the 2.39:1 frame.
        let refUp = abs(sunDir.z) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        let east = refUp.cross(sunDir).normalizedOrZero
        let north = sunDir.cross(east).normalizedOrZero
        let camDir = (sunDir * 0.76 + east * 0.44 + north * 0.42).normalizedOrZero
        let camPos = bPos + camDir * (body.radius * 3.15)
        let targetPt = bPos + (sunDir * 0.65 + east * 0.20 + north * 0.10).normalizedOrZero * (body.radius * 0.55)
        let look = (targetPt - camPos).normalizedOrZero
        let camRight = look.cross(north).normalizedOrZero
        let camUp = camRight.cross(look).normalizedOrZero
        stillPose = CameraPose(position: camPos, forward: look, up: camUp, fieldOfView: 48, near: 0.02)

        showsContractPanel = true
        showsFlightReplayBar = true
        objectWillChange.send()
        sync()
    }

    /// Scrubs the active 3D flight-path replay timeline to progress 0...1.
    func scrubFlightReplay(to progress: Double) {
        simulation.flightReplay.scrub(to: progress)
        objectWillChange.send()
        sync()
    }

    /// Toggles Cinema Mode 2.39:1 letterbox while in Flight Replay.
    func toggleReplayCinemaLetterbox() {
        if !simulation.cinemaMode.isActive {
            simulation.cinemaMode.isActive = true
            simulation.cinemaMode.letterbox = true
        } else {
            simulation.cinemaMode.letterbox.toggle()
        }
        objectWillChange.send()
        sync()
    }
}

// MARK: - Blurred-Glass Phase A HUD Panels (Dark & Light, Zero Truncation)

struct OrbitToSurfaceHUDPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.simulation.orbitToSurface.telemetry
        let phases = model.simulation.orbitToSurface.validPhases(for: t.world)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Orbit-to-Surface Entry")
                Spacer(minLength: 4)
                Text(t.world.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.gold.opacity(0.16), in: Capsule())
            }

            Text(t.world.outpostName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            // Phase pills (3-column grid so every phase label stays 100% untruncated)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(phases) { p in
                    let active = p == t.phase
                    Text(p.title)
                        .font(.system(size: 10, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? Color.white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(active ? Theme.gold.opacity(0.85) : Color.primary.opacity(0.09), in: Capsule())
                        .lineLimit(1)
                }
            }

            Divider()

            HStack(spacing: 10) {
                metric("Altitude", String(format: "%.1f km", t.altitudeKm), Theme.ice)
                metric("Mach", t.world.hasAtmosphere ? String(format: "M %.1f", t.mach) : "Vacuum", Theme.gold)
                metric("Dyn q", String(format: "%.1f kPa", t.dynamicPressureKPa), .primary)
            }

            HStack(spacing: 10) {
                metric("Heat Flux", String(format: "%.1f W/cm²", t.stagnationHeatFluxWcm2), t.plasmaSheathIntensity > 0.3 ? Theme.gold : .primary)
                metric("Shield", String(format: "%.0f K", t.heatShieldTempK), t.isThermalNominal ? Theme.green : Theme.red)
                metric("Ablator", String(format: "%.0f%%", t.ablatorMarginPercent), Theme.green)
            }

            HStack(spacing: 10) {
                metric("Glide Err", String(format: "%.2f°", t.glideSlopeErrorDeg), Theme.ice)
                metric("V-Speed", String(format: "%.1f m/s", t.verticalVelocityMs), .primary)
                metric("Range", String(format: "%.0f km", t.outpostDistanceKm), .primary)
            }

            // World switcher & next-phase step
            HStack(spacing: 5) {
                ForEach(DescentWorld.allCases) { w in
                    Button {
                        model.stageOrbitToSurfaceShowcase(w, phase: w.hasAtmosphere ? .atmosphericEntry : .poweredDescent)
                    } label: {
                        Text(w.title)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(w == t.world ? Color.white : .primary)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(w == t.world ? Theme.accent.opacity(0.85) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 2)
                Button { model.stepOrbitToSurfacePhase() } label: {
                    Text("Next Phase")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.gold.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
        }
        .hudCard()
    }

    private func metric(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 11.5, weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OuterSystemTritonPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let isUranus = model.simulation.ship.reference == .uranus
        let vents = Vent.of(.triton)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Outer System Frontier")
                Spacer(minLength: 4)
                Text(isUranus ? "Uranus 97.8°" : "Triton · Neptune")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.ice.opacity(0.16), in: Capsule())
            }

            if isUranus {
                Text("Uranus Tilted Ring System")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.primary).lineLimit(1)
                Text("97.8° axial obliquity · 13 narrow dark rings · pale cyan CH₄ Rayleigh haze.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    stat("Rings", "\(RingBands.uranus.count) Bands", Theme.ice)
                    stat("Epsilon", "51,149 km", .primary)
                    stat("Temp", "76 K", Theme.accent)
                }
            } else {
                Text("Triton Cryo-Geysers & Neptune")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.primary).lineLimit(1)
                Text("Retrograde orbit (156.9°) · Nitrogen cryo-plumes over cantaloupe terrain · Neptune Adams & Le Verrier rings.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    stat("Active Vents", "\(vents.count) Plumes", Theme.ice)
                    stat("Neptune Rings", "\(RingBands.neptune.count) Bands", Theme.accent)
                    stat("Surface", "38 K N₂", .primary)
                }
                HStack(spacing: 5) {
                    ForEach(vents.prefix(4), id: \.name) { v in
                        Text(v.name)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.primary.opacity(0.09), in: Capsule())
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 6) {
                Button { model.stageUranusNeptuneTritonShowcase() } label: {
                    Text("Triton + Neptune")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(!isUranus ? Color.white : .primary)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(!isUranus ? Theme.accent.opacity(0.85) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
                Button { model.stageUranusTiltedRingsShowcase() } label: {
                    Text("Uranus 97.8° Rings")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isUranus ? Color.white : .primary)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(isUranus ? Theme.ice.opacity(0.85) : Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
        }
        .hudCard()
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 11.5, weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InterstellarCometHUDPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let telem = InterstellarComet.borealis2549.telemetry(at: model.simulation.time)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Interstellar Flyby")
                Spacer(minLength: 4)
                Text("UNBOUND e > 1")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.ice.opacity(0.16), in: Capsule())
            }

            Text(telem.name)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            HStack(spacing: 10) {
                stat("Eccentricity", String(format: "e = %.2f", telem.eccentricity), Theme.ice)
                stat("Excess v∞", String(format: "%.1f km/s", telem.hyperbolicExcessKmS), Theme.gold)
                stat("Perihelion", String(format: "%.2f AU", telem.perihelionAU), .primary)
            }

            HStack(spacing: 10) {
                stat("Helio Dist", String(format: "%.2f AU", telem.heliocentricDistanceAU), .primary)
                stat("Speed", String(format: "%.1f km/s", telem.speedKmS), Theme.green)
                stat("v_escape", String(format: "%.1f km/s", telem.escapeSpeedKmS), .secondary)
            }

            HStack(spacing: 10) {
                stat("Coma", String(format: "%.0f km", telem.comaRadiusKm), Theme.ice)
                stat("Ion Tail", String(format: "%.1fM km", telem.ionTailLengthKm / 1e6), Theme.accent)
                stat("Dust Tail", String(format: "%.1fM km", telem.dustTailLengthKm / 1e6), Theme.gold)
            }
        }
        .hudCard()
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 11.5, weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct OrbitalSurfaceContractPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let engine = model.simulation.missionContracts
        let c = engine.activeContract

        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Caption("Multi-Leg Contract")
                Spacer(minLength: 4)
                Text("\(c.completedCount)/\(c.legs.count) Legs")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.green)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Theme.green.opacity(0.16), in: Capsule())
            }

            Text(c.title)
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.primary).lineLimit(1)
            Text(c.subtitle)
                .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(c.legs.enumerated()), id: \.element.id) { idx, leg in
                    let isCurrent = idx == c.activeLegIndex
                    Button {
                        model.simulation.missionContracts.jumpToLeg(idx)
                        model.objectWillChange.send()
                        model.sync()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: leg.isCompleted ? "checkmark.circle.fill" : (isCurrent ? "scope" : "circle"))
                                .font(.system(size: 11))
                                .foregroundStyle(leg.isCompleted ? Theme.green : (isCurrent ? Theme.gold : .secondary))
                            Text(leg.title)
                                .font(.system(size: 11, weight: isCurrent ? .bold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(String(format: "%.0f m/s", leg.targetDeltaVMs))
                                .font(.system(size: 10, weight: .medium)).monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(isCurrent ? Theme.gold.opacity(0.16) : Color.primary.opacity(0.09).opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Text(String(format: "Δv %.0f / %.0f m/s", c.deltaVUsedMs, c.deltaVBudgetMs))
                    .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(String(format: "Payload %.0f kg", c.payloadMassKg))
                    .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ice)
            }
        }
        .hudCard()
    }
}

struct FlightReplayCinemaBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let replay = model.simulation.flightReplay
        let sample = replay.sample()
        let letterboxOn = model.simulation.cinemaMode.isActive && model.simulation.cinemaMode.letterbox

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Caption("3D Flight Replay")
                Text(replay.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let s = sample {
                    Text(String(format: "%@ · %.1f km · %.2f km/s", s.phaseLabel, s.altitudeKm, s.speedKmS))
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.gold)
                        .lineLimit(1)
                }
                Button {
                    model.toggleReplayCinemaLetterbox()
                } label: {
                    Text(letterboxOn ? "2.39:1 Film" : "Full Frame")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(letterboxOn ? Color.white : .primary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(letterboxOn ? Theme.gold.opacity(0.85) : Color.primary.opacity(0.09), in: Capsule())
                }.buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    model.simulation.flightReplay.togglePlay()
                    model.objectWillChange.send()
                } label: {
                    Image(systemName: replay.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 22)
                        .background(Theme.accent.opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)

                Slider(
                    value: Binding(
                        get: { model.simulation.flightReplay.scrubProgress },
                        set: { model.scrubFlightReplay(to: $0) }
                    ),
                    in: 0...1
                )
                .tint(Theme.gold)

                Text(String(format: "%.0f%%", replay.scrubProgress * 100.0))
                    .font(.system(size: 11, weight: .bold)).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)

                Button {
                    model.simulation.flightReplay.cyclePlaybackSpeed()
                    model.objectWillChange.send()
                } label: {
                    Text(String(format: "%.1f×", replay.playbackSpeed))
                        .font(.system(size: 10.5, weight: .bold)).monospacedDigit()
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: 600)
        .hudCard()
    }
}
