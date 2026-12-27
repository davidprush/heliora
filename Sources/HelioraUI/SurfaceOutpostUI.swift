import HelioraCore
import HelioraMetal
import HelioraMLX
import simd
import SwiftUI

// MARK: - AppModel Phase B Surface Outpost & MLX Pathfinding Actions (1.12.0)

public extension AppModel {
    /// Places a modular surface outpost unit on the active world.
    func placeOutpostModule(_ kind: OutpostModuleKind) {
        _ = simulation.surfaceOutpost.placeModule(kind)
        refreshAdaptiveMission()
        objectWillChange.send()
        sync()
    }

    /// Removes the last placed surface outpost module (keeping at least the primary habitat).
    func removeLastOutpostModule() {
        _ = simulation.surfaceOutpost.removeLastModule()
        refreshAdaptiveMission()
        objectWillChange.send()
        sync()
    }

    /// Runs the MLX GPU (or Swift CPU fallback) terrain-aware rover pathfinder on the active world.
    func computeSurfaceTerrainPath(for world: RoverWorld) {
        let req = TerrainPathRequest(
            world: world,
            startEastMeters: simulation.rover.eastMeters,
            startNorthMeters: simulation.rover.northMeters,
            goalEastMeters: -26.0,
            goalNorthMeters: -44.0,
            gridSize: 24,
            cellSizeMeters: 6.0
        )
        let solver = ComputeBackends.terrainPathfinder(settings.graphics.compute)
        let sol = solver.solve(req)
        simulation.terrainPathSolution = sol
        terrainPathSolution = sol
        refreshAdaptiveMission()
        objectWillChange.send()
        sync()
    }

    /// Updates Adaptive Mission Director objectives from current world, outpost, core samples, and MLX hazard scores.
    func refreshAdaptiveMission() {
        let world = simulation.surfaceOutpost.world
        let samples = simulation.rover.coreSamples.filter { $0.body == world.body }.count
        adaptiveObjectives = SurfaceMissionDirector.recommend(
            world: world,
            outpost: simulation.surfaceOutpost,
            coreSampleCount: samples,
            path: terrainPathSolution ?? simulation.terrainPathSolution
        )
    }

    /// Stages a Phase B Low-Gravity Surface Outpost & MLX Rover Expedition on Luna, Mars, Titan, or Europa.
    func stageSurfaceOutpostShowcase(_ world: RoverWorld) {
        activeShowcasePreset = nil
        showsSpectralDrawer = false
        showsStationBuilder = false
        showsEVAPanel = false
        showsRendezvousPanel = false
        simulation.eva.isActive = false
        simulation.rendezvousSolution = nil

        deployRoverOutpost(world)
        simulation.surfaceOutpost = SurfaceOutpostState(world: world)
        // Position rover so chase camera frames rover, glowing MLX route, outpost modules, and landed ISV Meridian together
        simulation.rover.eastMeters = 24.0
        simulation.rover.northMeters = 20.0
        simulation.rover.heading = atan2(-24.0, -20.0) + 0.14
        simulation.rover.speed = world == .europa ? 3.2 : 3.8
        simulation.rover.dustIntensity = world == .titan ? 0.42 : 0.72
        simulation.syncRoverSuspension()

        showsSurface = true
        showsSurfaceOutpostPanel = true
        computeSurfaceTerrainPath(for: world)
        flightCamera = .flight(.surface)
        objectWillChange.send()
        sync()
    }
}

// MARK: - Blurred-Glass Phase B Surface Outpost, MLX Route & Mission Director HUD

struct SurfaceOutpostPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let outpost = model.simulation.surfaceOutpost
        let world = outpost.world
        let path = model.terrainPathSolution ?? model.simulation.terrainPathSolution

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("Surface Outpost")
                Spacer(minLength: 4)
                Text(String(format: "%.2f m/s²", world.gravityMPS2))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.ice)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.ice.opacity(0.18)))
            }

            // 4-world selector (Luna, Mars, Titan, Europa) — 4 equal columns, zero truncation
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                ForEach(RoverWorld.allCases) { w in
                    Button { model.stageSurfaceOutpostShowcase(w) } label: {
                        Text(w.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .foregroundStyle(w == world ? .white : .primary)
                            .background(RoundedRectangle(cornerRadius: 6).fill(w == world ? Theme.accent : Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 3.5) {
                Row("Site", world.outpostName, tint: Theme.gold)
                Row("Modules", "\(outpost.modules.count) units · \(String(format: "%.1f t", outpost.totalMassTonnes))")
                Row("Net Power", String(format: "%+.0f kW (%@)", outpost.netPowerKW, world.prefersRTG ? "RTG" : "Solar"), tint: outpost.netPowerKW >= 0 ? Theme.ice : Theme.gold)
                Row("Crew · Comms", "\(outpost.crewCapacity) crew · \(outpost.commsLatencyLabel)")
            }

            // Modular outpost placement controls
            HStack(spacing: 5) {
                ForEach(OutpostModuleKind.allCases) { kind in
                    Button { model.placeOutpostModule(kind) } label: {
                        Text("+ \(kind.shortTitle)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // MLX Terrain-Aware Pathfinding readout
            HStack {
                Caption("MLX Terrain Route")
                Spacer(minLength: 4)
                if let path {
                    Text(path.backendName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(path.usesGPU ? Theme.ice : Theme.gold)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill((path.usesGPU ? Theme.ice : Theme.gold).opacity(0.18)))
                }
            }

            if let path {
                VStack(alignment: .leading, spacing: 3.5) {
                    Row("Safe Route", String(format: "%.0f m · %.0f s drive", path.totalDistanceMeters, path.estimatedDriveSeconds))
                    Row("Max Slope", String(format: "%.1f° (limit %.0f°)", path.maxSlopeDeg, world.maxSafeSlopeDeg))
                    Row("Hazard · GPU", String(format: "%.0f%% · %.2f ms", path.meanHazardScore * 100.0, path.solveTimeMs))
                }
            }

            if let primary = model.adaptiveObjectives.first {
                Divider()
                HStack {
                    Caption("Mission Director")
                    Spacer(minLength: 4)
                    Text(primary.hazardBadge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.gold)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.gold.opacity(0.18)))
                }
                Text(primary.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(primary.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                ActionButton("Recompute Route", icon: "point.topleft.down.curvedto.point.bottomright.up", primary: true) {
                    model.computeSurfaceTerrainPath(for: world)
                }
                ActionButton("Remove", icon: "minus.circle") {
                    model.removeLastOutpostModule()
                }
                .disabled(outpost.modules.count <= 1)
            }
        }
        .hudCard()
    }
}
