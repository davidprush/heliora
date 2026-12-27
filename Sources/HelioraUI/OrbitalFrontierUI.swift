import HelioraCore
import HelioraMetal
import HelioraMLX
import simd
import SwiftUI

// MARK: - AppModel Phase A Orbital Frontier Actions (1.12.0)

public extension AppModel {
    /// Attaches a modular orbital station block to the next open port on the active station.
    func attachStationModule(_ kind: StationModuleKind) {
        _ = simulation.stationAssembly.attachModule(kind)
        objectWillChange.send()
        sync()
    }

    /// Detaches the most recently added station module.
    func detachLastStationModule() {
        _ = simulation.stationAssembly.detachLastModule()
        objectWillChange.send()
        sync()
    }

    /// Cycles the active docking bay collar on the modular orbital station.
    func cycleStationDockingBay() {
        simulation.stationAssembly.cycleActiveDockingBay()
        objectWillChange.send()
        sync()
    }

    /// Aligns & soft/hard docks ISV Meridian at the selected modular docking bay.
    func toggleModularBayDocking() {
        switch simulation.stationAssembly.dockState {
        case .undocked:
            simulation.stationAssembly.setDockState(.approaching)
            simulation.rcsActivity = Vec3(0.45, -0.30, 0.25)
        case .approaching:
            simulation.stationAssembly.setDockState(.softCapture)
            simulation.rcsActivity = Vec3(0.20, 0.15, -0.10)
        case .softCapture:
            simulation.stationAssembly.setDockState(.hardDocked)
            simulation.rcsActivity = .zero
        case .hardDocked:
            simulation.stationAssembly.setDockState(.undocked, vessel: nil)
            simulation.rcsActivity = Vec3(-0.35, 0, 0.15)
        }
        objectWillChange.send()
        sync()
    }

    /// Resets the modular station to its balanced baseline configuration.
    func resetModularStation() {
        simulation.stationAssembly.resetToBaseline()
        objectWillChange.send()
        sync()
    }

    /// Advances the simulation clock along the station's circular orbit until the station is in full sunlight.
    private func advanceToSunlitStation(_ station: StationID) {
        let st = station.station
        let step = st.period / 24.0
        for _ in 0..<24 {
            let at = simulation.ephemeris[st.body].position + st.local(at: simulation.time).position
            if Eclipse.sunlight(at: at, in: simulation.ephemeris).view.share > 0.99 { break }
            simulation.advance(by: step)
        }
    }

    /// Deploys Zero-G EVA Suit mode at the specified orbital station.
    func deployEVA(at station: StationID = .meridianDock) {
        tab = .flight
        advanceToSunlitStation(station)
        placeAtStation(station, distance: 0.12)
        simulation.stationAssembly.station = station
        simulation.eva = EVASuitState.deployed(at: station)
        simulation.evaInput = EVAInput()
        showsStationBuilder = false
        showsRendezvousPanel = false
        showsEVAPanel = true
        flightCamera = CameraRig(preset: .eva, yaw: 0.42, pitch: 0.16, distance: 8.5, fieldOfView: 52)
        objectWillChange.send()
        sync()
    }

    /// Stows the EVA suit and returns to ISV Meridian flight deck.
    func stowEVA() {
        simulation.eva.isActive = false
        showsEVAPanel = false
        flightCamera = .flight(.chase)
        objectWillChange.send()
        sync()
    }

    /// Applies a short 6-DOF jetpack impulse during Zero-G EVA.
    func pulseEVAJetpack(surge: Double = 0, sway: Double = 0, heave: Double = 0) {
        guard simulation.eva.isActive else { return }
        let input = EVAInput(surge: surge, sway: sway, heave: heave, killRot: true)
        EVAPhysics.step(&simulation.eva, input: input, dt: 0.18)
        simulation.eva.rcsBurst = SIMD3(surge, sway, heave)
        objectWillChange.send()
        sync()
    }

    /// Toggles EVA magnetic boots lock.
    func toggleEVAMagBoots() {
        simulation.eva.magneticBootsEngaged.toggle()
        if simulation.eva.magneticBootsEngaged {
            simulation.eva.velocityMPS = .zero
            simulation.eva.rcsBurst = .zero
        }
        objectWillChange.send()
        sync()
    }

    /// Toggles EVA camera between Chase and Helmet Visor.
    func toggleEVACameraMode() {
        simulation.eva.cameraMode = simulation.eva.cameraMode == .thirdPerson ? .visor : .thirdPerson
        objectWillChange.send()
        sync()
    }

    /// Runs the MLX GPU (or Swift CPU fallback) orbital rendezvous solver for the active station.
    func solveOrbitalRendezvous(station: StationID = .meridianDock, phaseAngleDeg: Double = 14.5) {
        let st = station.station
        let req = RendezvousRequest(
            body: st.body,
            station: station,
            chaserAltitudeKm: max(st.altitude - 125.0, 110.0),
            targetAltitudeKm: st.altitude,
            phaseAngleDeg: phaseAngleDeg,
            shipPropellantDeltaVMPS: max(simulation.specification.deltaV(propellant: simulation.ship.propellant) * 1000.0, 2400.0),
            waypointCount: 48
        )
        let solver = ComputeBackends.rendezvous(settings.graphics.compute)
        let solution = solver.solve(req)
        simulation.rendezvousSolution = solution
        rendezvousSolution = solution
        objectWillChange.send()
        sync()
    }

    /// Stages the Phase A Orbital Station Modular Construction showcase view.
    func stageModularStationShowcase() {
        tab = .flight
        activeShowcasePreset = nil
        showsSpectralDrawer = false
        showsEVAPanel = false
        showsRendezvousPanel = false
        simulation.eva.isActive = false
        simulation.rendezvousSolution = nil
        advanceToSunlitStation(.meridianDock)
        placeAtStation(.meridianDock, distance: 0.095)
        simulation.stationAssembly = OrbitalStationAssembly(station: .meridianDock)
        _ = simulation.stationAssembly.attachModule(.habitat)
        simulation.stationAssembly.setDockState(.approaching)
        simulation.rcsActivity = Vec3(0.55, -0.32, 0.22)
        showsDocking = true
        showsStationBuilder = true
        // Crisp 3/4 sunlit chase view looking past ISV Meridian directly onto the modular station & docking collar
        flightCamera = CameraRig(preset: .chase, yaw: 0.56, pitch: 0.20, distance: 78, fieldOfView: 52)
        objectWillChange.send()
        sync()
    }

    /// Stages the Phase A MLX Orbital Rendezvous Guidance & RCS Docking Approach showcase view.
    func stageRendezvousShowcase() {
        tab = .flight
        activeShowcasePreset = nil
        showsSpectralDrawer = false
        showsEVAPanel = false
        showsStationBuilder = false
        simulation.eva.isActive = false
        advanceToSunlitStation(.meridianDock)
        placeAtStation(.meridianDock, distance: 0.135)
        simulation.stationAssembly = OrbitalStationAssembly(station: .meridianDock)
        simulation.stationAssembly.setDockState(.approaching)
        simulation.rcsActivity = Vec3(0.75, -0.45, 0.35)
        showsDocking = false
        showsRendezvousPanel = true
        solveOrbitalRendezvous(station: .meridianDock, phaseAngleDeg: 14.5)
        flightCamera = CameraRig(preset: .chase, yaw: 0.64, pitch: 0.24, distance: 92, fieldOfView: 54)
        objectWillChange.send()
        sync()
    }
}

// MARK: - Blurred-Glass Phase A HUD Panels (Zero Truncation, Dark & Light)

struct OrbitalStationBuilderPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let a = model.simulation.stationAssembly
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Orbital Station Builder")
                Spacer(minLength: 4)
                Text("\(a.modules.count) Modules")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.ice.opacity(0.18)))
            }

            // Live mass, power, thermal, crew, and active docking bay stats
            VStack(alignment: .leading, spacing: 4) {
                Row("Station", a.station.name)
                Row("Total Mass", String(format: "%.1f t", a.totalMassTonnes))
                Row("Net Power", String(format: "%+.0f kW", a.netPowerKW), tint: a.netPowerKW >= 0 ? Theme.ice : Theme.gold)
                Row("Thermal Margin", String(format: "%+.0f kW", a.thermalMarginKW))
                Row("Crew Capacity", "\(a.crewCapacity) crew")
                if let bay = a.activeDockingBay {
                    Row("Active Bay", bay.label, tint: Theme.gold)
                }
                Row("Bay Status", a.dockState.title, tint: a.dockState == .hardDocked ? Color.green : Theme.ice)
            }

            Divider()

            Caption("Attach Module")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(StationModuleKind.allCases) { kind in
                    Button { model.attachStationModule(kind) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 10.5))
                            Text(kind.shortTitle).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.08)))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .disabled(a.openConstructionPorts.isEmpty)
                }
            }

            HStack(spacing: 6) {
                ActionButton("Cycle Bay", icon: "arrow.triangle.2.circlepath") { model.cycleStationDockingBay() }
                ActionButton("Detach", icon: "minus.circle") { model.detachLastStationModule() }
                    .disabled(a.modules.isEmpty)
            }

            HStack(spacing: 6) {
                ActionButton(a.dockState == .hardDocked ? "Undock" : "Align & Dock", icon: "link.circle.fill", primary: true) {
                    model.toggleModularBayDocking()
                }
                ActionButton("EVA Suit", icon: "figure.walk") {
                    model.deployEVA(at: a.station)
                }
            }
        }
        .hudCard()
    }
}

struct EVAHUDPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let eva = model.simulation.eva
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Zero-G EVA Suit")
                Spacer(minLength: 4)
                Text(eva.magneticBootsEngaged ? "Mag-Boots" : "6-DOF Free")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(eva.magneticBootsEngaged ? Theme.gold : Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill((eva.magneticBootsEngaged ? Theme.gold : Theme.ice).opacity(0.18)))
            }

            VStack(alignment: .leading, spacing: 4) {
                Row("Anchor", eva.tether.label)
                Row("Tether Range", String(format: "%.1f / %.0f m", eva.distanceToAnchorMeters, eva.tether.maxLengthMeters))
                Row("Tether Status", eva.isTetherTaut ? String(format: "Taut · %.0f N", eva.tetherTensionN) : "Slack · Safe", tint: eva.isTetherTaut ? Theme.gold : Theme.ice)
                Row("Relative Speed", String(format: "%.2f m/s", eva.speedMPS))
                Row("N₂ Propellant", String(format: "%.2f kg (%.1f m/s)", eva.propellantKg, eva.remainingDeltaVMPS))
                Row("O₂ · Battery", String(format: "%.1f%% · %.1f%%", eva.o2Percent, eva.batteryPercent))
            }

            Divider()

            Caption("6-DOF Jetpack Impulse")
            HStack(spacing: 6) {
                ActionButton("Forward", icon: "arrow.up") { model.pulseEVAJetpack(surge: 0.7) }
                ActionButton("Aft", icon: "arrow.down") { model.pulseEVAJetpack(surge: -0.7) }
                ActionButton("Zenith", icon: "arrow.up.to.line") { model.pulseEVAJetpack(heave: 0.7) }
            }

            HStack(spacing: 6) {
                ActionButton(eva.cameraMode == .thirdPerson ? "Visor Cam" : "EVA Chase", icon: "eye") {
                    model.toggleEVACameraMode()
                }
                ActionButton(eva.magneticBootsEngaged ? "Release Boots" : "Mag-Boots", icon: "bolt.shield") {
                    model.toggleEVAMagBoots()
                }
            }

            ActionButton("Return to ISV Meridian", icon: "arrow.uturn.backward.circle.fill", primary: true) {
                model.stowEVA()
            }
        }
        .hudCard()
    }
}

struct RendezvousGuidancePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let sol = model.rendezvousSolution ?? model.simulation.rendezvousSolution
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("MLX Rendezvous Solver")
                Spacer(minLength: 4)
                if let sol {
                    Text(sol.backendName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(sol.usesGPU ? Theme.ice : Theme.gold)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill((sol.usesGPU ? Theme.ice : Theme.gold).opacity(0.18)))
                }
            }

            if let sol {
                VStack(alignment: .leading, spacing: 4) {
                    Row("Target Station", sol.request.station.name)
                    Row("Phase Angle", String(format: "%.1f° (Lead %.1f°)", sol.request.phaseAngleDeg, sol.phaseLeadDeg))
                    Row("Transfer Time", Readout.duration(sol.transferTimeSeconds))
                    Row("Burn 1 (Phase)", String(format: "%.1f m/s", sol.burn1DeltaVMPS), tint: Theme.gold)
                    Row("Burn 2 (Capture)", String(format: "%.1f m/s", sol.burn2DeltaVMPS), tint: Theme.ice)
                    Row("Total Δv", String(format: "%.1f m/s", sol.totalDeltaVMPS))
                    Row("Fuel Margin", sol.fuelMarginMPS >= 1000 ? "+" + Readout.speed(sol.fuelMarginMPS / 1000.0) : String(format: "%+.0f m/s", sol.fuelMarginMPS), tint: sol.fuelMarginMPS >= 250 ? Color.green : Theme.gold)
                    Row("Corridor", sol.corridorStatus, tint: sol.fuelMarginMPS >= 250 ? Theme.ice : Theme.gold)
                    Row("Solve Latency", String(format: "%.2f ms · %d pts", sol.solveTimeMs, sol.waypoints.count))
                }
            } else {
                Text("Compute a two-burn Clohessy-Wiltshire orbital rendezvous corridor to the active station.")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                ActionButton("Recompute", icon: "cpu", primary: true) {
                    model.solveOrbitalRendezvous(station: model.simulation.stationAssembly.station)
                }
                ActionButton("Station Builder", icon: "cube.transparent") {
                    model.showsRendezvousPanel = false
                    model.showsStationBuilder = true
                }
            }
        }
        .hudCard()
    }
}
