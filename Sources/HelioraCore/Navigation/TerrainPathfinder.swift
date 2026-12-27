import Foundation
import simd

/// Request for terrain-aware safe rover pathfinding across a local surface grid.
public struct TerrainPathRequest: Hashable, Codable, Sendable {
    public var world: RoverWorld
    public var startEastMeters: Double
    public var startNorthMeters: Double
    public var goalEastMeters: Double
    public var goalNorthMeters: Double
    public var gridSize: Int
    public var cellSizeMeters: Double

    public init(
        world: RoverWorld = .mars,
        startEastMeters: Double = 22.0,
        startNorthMeters: Double = 17.0,
        goalEastMeters: Double = 88.0,
        goalNorthMeters: Double = 62.0,
        gridSize: Int = 24,
        cellSizeMeters: Double = 8.0
    ) {
        self.world = world
        self.startEastMeters = startEastMeters
        self.startNorthMeters = startNorthMeters
        self.goalEastMeters = goalEastMeters
        self.goalNorthMeters = goalNorthMeters
        self.gridSize = max(8, min(gridSize, 48))
        self.cellSizeMeters = max(2.0, cellSizeMeters)
    }
}

/// One node along a terrain-aware rover expedition route.
public struct TerrainPathNode: Hashable, Codable, Sendable {
    public let eastMeters: Double
    public let northMeters: Double
    public let elevationMeters: Double
    public let slopeDeg: Double
    public let hazardScore: Double

    public init(eastMeters: Double, northMeters: Double, elevationMeters: Double, slopeDeg: Double, hazardScore: Double) {
        self.eastMeters = eastMeters
        self.northMeters = northMeters
        self.elevationMeters = elevationMeters
        self.slopeDeg = slopeDeg
        self.hazardScore = hazardScore
    }
}

/// Result of MLX GPU or Swift CPU terrain-aware rover pathfinding.
public struct TerrainPathSolution: Hashable, Codable, Sendable {
    public let request: TerrainPathRequest
    public let waypoints: [TerrainPathNode]
    public let totalDistanceMeters: Double
    public let maxSlopeDeg: Double
    public let meanHazardScore: Double
    public let estimatedDriveSeconds: Double
    public let backendName: String
    public let usesGPU: Bool
    public let solveTimeMs: Double

    public init(
        request: TerrainPathRequest,
        waypoints: [TerrainPathNode],
        totalDistanceMeters: Double,
        maxSlopeDeg: Double,
        meanHazardScore: Double,
        estimatedDriveSeconds: Double,
        backendName: String,
        usesGPU: Bool,
        solveTimeMs: Double
    ) {
        self.request = request
        self.waypoints = waypoints
        self.totalDistanceMeters = totalDistanceMeters
        self.maxSlopeDeg = maxSlopeDeg
        self.meanHazardScore = meanHazardScore
        self.estimatedDriveSeconds = estimatedDriveSeconds
        self.backendName = backendName
        self.usesGPU = usesGPU
        self.solveTimeMs = solveTimeMs
    }
}

/// Shared interface for Swift CPU and MLX GPU terrain-aware pathfinders.
public protocol TerrainPathfinder: Sendable {
    var backendName: String { get }
    var usesGPU: Bool { get }
    func solve(_ request: TerrainPathRequest) -> TerrainPathSolution
}

/// Shared deterministic terrain-grid synthesis & A* route extractor so CPU and MLX GPU compute identical cost grids.
public enum TerrainPathCore {
    /// Evaluates the local world-tuned height surface (metres) on a grid of (east, north) coordinates.
    public static func sampleElevations(for request: TerrainPathRequest) -> (originEast: Double, originNorth: Double, elevations: [Float]) {
        let n = request.gridSize
        let step = request.cellSizeMeters
        let midE = 0.5 * (request.startEastMeters + request.goalEastMeters)
        let midN = 0.5 * (request.startNorthMeters + request.goalNorthMeters)
        let originE = midE - 0.5 * Double(n - 1) * step
        let originN = midN - 0.5 * Double(n - 1) * step

        // World-specific relief amplitude & ridge frequency matching each world's geology
        let (amp, freq, ridgeBoost): (Double, Double, Double)
        switch request.world {
        case .luna:   (amp, freq, ridgeBoost) = (2.8, 0.032, 0.25)
        case .mars:   (amp, freq, ridgeBoost) = (4.2, 0.028, 0.45)
        case .titan:  (amp, freq, ridgeBoost) = (1.9, 0.024, 0.18)
        case .europa: (amp, freq, ridgeBoost) = (3.6, 0.042, 0.72)
        }

        var heights = [Float](repeating: 0, count: n * n)
        for r in 0..<n {
            let north = originN + Double(r) * step
            for c in 0..<n {
                let east = originE + Double(c) * step
                let wave1 = sin(east * freq) * cos(north * freq * 0.9)
                let wave2 = sin((east + north) * freq * 1.45 + 1.1)
                let ridge = abs(cos((east - north * 0.7) * freq * 1.2))
                let h = amp * (0.55 * wave1 + 0.30 * wave2 + ridgeBoost * (1.0 - ridge))
                heights[r * n + c] = Float(h)
            }
        }
        return (originE, originN, heights)
    }

    /// Runs deterministic 8-connected A* on the computed slope/hazard grid.
    public static func extractPath(
        request: TerrainPathRequest,
        originEast: Double,
        originNorth: Double,
        elevations: [Float],
        slopesDeg: [Float],
        hazards: [Float],
        backendName: String,
        usesGPU: Bool,
        solveTimeMs: Double
    ) -> TerrainPathSolution {
        let n = request.gridSize
        let step = request.cellSizeMeters

        func clampIdx(_ v: Int) -> Int { max(0, min(n - 1, v)) }
        let startC = clampIdx(Int(((request.startEastMeters - originEast) / step).rounded()))
        let startR = clampIdx(Int(((request.startNorthMeters - originNorth) / step).rounded()))
        let goalC = clampIdx(Int(((request.goalEastMeters - originEast) / step).rounded()))
        let goalR = clampIdx(Int(((request.goalNorthMeters - originNorth) / step).rounded()))

        let start = startR * n + startC
        let goal = goalR * n + goalC

        var gScore = [Double](repeating: .infinity, count: n * n)
        var fScore = [Double](repeating: .infinity, count: n * n)
        var cameFrom = [Int](repeating: -1, count: n * n)
        var closed = [Bool](repeating: false, count: n * n)
        var open: [Int] = [start]

        func heuristic(_ idx: Int) -> Double {
            let r = idx / n, c = idx % n
            return hypot(Double(r - goalR), Double(c - goalC)) * step
        }

        gScore[start] = 0
        fScore[start] = heuristic(start)

        let dirs = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]
        while !open.isEmpty {
            var bestPos = 0
            for i in 1..<open.count where fScore[open[i]] < fScore[open[bestPos]] { bestPos = i }
            let cur = open.remove(at: bestPos)
            if cur == goal { break }
            if closed[cur] { continue }
            closed[cur] = true

            let cr = cur / n, cc = cur % n
            for (dr, dc) in dirs {
                let nr = cr + dr, nc = cc + dc
                guard nr >= 0, nr < n, nc >= 0, nc < n else { continue }
                let nxt = nr * n + nc
                if closed[nxt] { continue }
                let moveDist = (dr == 0 || dc == 0) ? step : step * 1.41421356
                let penalty = 1.0 + Double(hazards[nxt]) * 4.5
                let tentative = gScore[cur] + moveDist * penalty
                if tentative < gScore[nxt] {
                    cameFrom[nxt] = cur
                    gScore[nxt] = tentative
                    fScore[nxt] = tentative + heuristic(nxt)
                    if !open.contains(nxt) { open.append(nxt) }
                }
            }
        }

        var indices: [Int] = []
        var cur = goal
        if cameFrom[cur] != -1 || cur == start {
            while cur != -1 {
                indices.append(cur)
                if cur == start { break }
                cur = cameFrom[cur]
            }
            indices.reverse()
        } else {
            indices = [start, goal]
        }

        var waypoints: [TerrainPathNode] = []
        waypoints.reserveCapacity(indices.count)
        var totalDist = 0.0
        var maxSlope = 0.0
        var sumHazard = 0.0
        for (i, idx) in indices.enumerated() {
            let r = idx / n, c = idx % n
            let e = originEast + Double(c) * step
            let no = originNorth + Double(r) * step
            let elev = Double(elevations[idx])
            let sl = Double(slopesDeg[idx])
            let hz = Double(hazards[idx])
            if i > 0 {
                let prev = waypoints[i - 1]
                totalDist += hypot(e - prev.eastMeters, no - prev.northMeters)
            }
            maxSlope = max(maxSlope, sl)
            sumHazard += hz
            waypoints.append(TerrainPathNode(eastMeters: e, northMeters: no, elevationMeters: elev, slopeDeg: sl, hazardScore: hz))
        }

        let meanHazard = waypoints.isEmpty ? 0 : sumHazard / Double(waypoints.count)
        let cruiseSpeed = max(2.2, 6.2 * request.world.tractionFactor)
        return TerrainPathSolution(
            request: request,
            waypoints: waypoints,
            totalDistanceMeters: totalDist,
            maxSlopeDeg: maxSlope,
            meanHazardScore: meanHazard,
            estimatedDriveSeconds: totalDist / cruiseSpeed,
            backendName: backendName,
            usesGPU: usesGPU,
            solveTimeMs: solveTimeMs
        )
    }
}

/// Deterministic Swift CPU terrain slope/hazard grid & safe-route solver.
public struct CPUTerrainPathfinder: TerrainPathfinder {
    public let backendName = "Swift CPU"
    public let usesGPU = false

    public init() {}

    public func solve(_ request: TerrainPathRequest) -> TerrainPathSolution {
        let began = DispatchTime.now().uptimeNanoseconds
        let n = request.gridSize
        let step = Float(request.cellSizeMeters)
        let safeSlope = Float(request.world.maxSafeSlopeDeg)
        let (originE, originN, elevations) = TerrainPathCore.sampleElevations(for: request)

        var slopes = [Float](repeating: 0, count: n * n)
        var hazards = [Float](repeating: 0, count: n * n)
        for r in 0..<n {
            for c in 0..<n {
                let left = elevations[r * n + max(0, c - 1)]
                let right = elevations[r * n + min(n - 1, c + 1)]
                let down = elevations[max(0, r - 1) * n + c]
                let up = elevations[min(n - 1, r + 1) * n + c]
                let gx = (right - left) / (2.0 * step)
                let gy = (up - down) / (2.0 * step)
                let grad = sqrt(gx * gx + gy * gy)
                let slopeDeg = atan(grad) * (180.0 / Float.pi)
                let roughness = abs(elevations[r * n + c] - 0.25 * (left + right + down + up))
                let hazard = min(max((slopeDeg / safeSlope) * 0.72 + roughness * 0.28, 0.0), 1.0)
                slopes[r * n + c] = slopeDeg
                hazards[r * n + c] = hazard
            }
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        return TerrainPathCore.extractPath(
            request: request,
            originEast: originE,
            originNorth: originN,
            elevations: elevations,
            slopesDeg: slopes,
            hazards: hazards,
            backendName: backendName,
            usesGPU: false,
            solveTimeMs: ms
        )
    }
}

// MARK: - Adaptive Surface Mission Director (1.12.0 Phase B)

public struct SurfaceMissionObjective: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let detail: String
    public let priority: String
    public let targetEastMeters: Double
    public let targetNorthMeters: Double
    public let hazardBadge: String

    public init(id: String, title: String, detail: String, priority: String, targetEastMeters: Double, targetNorthMeters: Double, hazardBadge: String) {
        self.id = id
        self.title = title
        self.detail = detail
        self.priority = priority
        self.targetEastMeters = targetEastMeters
        self.targetNorthMeters = targetNorthMeters
        self.hazardBadge = hazardBadge
    }
}

public enum SurfaceMissionDirector {
    /// Recommends adaptive expedition objectives based on world geology, outpost readiness, and MLX hazard score.
    public static func recommend(
        world: RoverWorld,
        outpost: SurfaceOutpostState,
        coreSampleCount: Int,
        path: TerrainPathSolution?
    ) -> [SurfaceMissionObjective] {
        var list: [SurfaceMissionObjective] = []

        if outpost.netPowerKW < 10 {
            list.append(SurfaceMissionObjective(
                id: "power-expand",
                title: world.prefersRTG ? "Deploy RTG Power Array" : "Deploy Solar Power Array",
                detail: "Outpost net power margin is tight ((Int(outpost.netPowerKW)) kW); expand power before deep traversal.",
                priority: "Engineering",
                targetEastMeters: -14,
                targetNorthMeters: -12,
                hazardBadge: "Power"
            ))
        }

        if !outpost.hasCommsRelay {
            list.append(SurfaceMissionObjective(
                id: "comms-deploy",
                title: "Erect High-Gain Comms Relay",
                detail: "Establish continuous orbital telemetry uplink ((outpost.commsLatencyLabel) one-way light time).",
                priority: "Engineering",
                targetEastMeters: 18,
                targetNorthMeters: -6,
                hazardBadge: "Comms"
            ))
        }

        let hazardLabel: String
        if let p = path {
            hazardLabel = p.meanHazardScore < 0.30 ? "Low Hazard" : (p.meanHazardScore < 0.55 ? "Moderate" : "High Slope")
        } else {
            hazardLabel = "Survey"
        }

        switch world {
        case .europa:
            list.append(SurfaceMissionObjective(
                id: "europa-cryo-vent",
                title: "Sample Conamara Cryo-Vent",
                detail: "Follow MLX low-slip ice route to active brine plume fissure beneath Jupiter.",
                priority: "Primary",
                targetEastMeters: 74,
                targetNorthMeters: 52,
                hazardBadge: hazardLabel
            ))
        case .mars:
            list.append(SurfaceMissionObjective(
                id: "mars-jezero-strata",
                title: "Core Jezero Delta Scarp",
                detail: "Traverse sedimentary ridge via MLX safe corridor for hydrated clay stratigraphy.",
                priority: "Primary",
                targetEastMeters: 82,
                targetNorthMeters: 56,
                hazardBadge: hazardLabel
            ))
        case .titan:
            list.append(SurfaceMissionObjective(
                id: "titan-kraken-shore",
                title: "Survey Kraken Mare Shore",
                detail: "Map reflective CH₄–C₂H₆ shoreline bathymetry and organic tholin dunes.",
                priority: "Primary",
                targetEastMeters: 70,
                targetNorthMeters: 48,
                hazardBadge: hazardLabel
            ))
        case .luna:
            list.append(SurfaceMissionObjective(
                id: "luna-regolith-crater",
                title: "Inspect Mare Basalt Rim",
                detail: "Drive along sun-lit crater rim for high-Ti ilmenite core extraction.",
                priority: "Primary",
                targetEastMeters: 78,
                targetNorthMeters: 54,
                hazardBadge: hazardLabel
            ))
        }

        if coreSampleCount < 2 {
            list.append(SurfaceMissionObjective(
                id: "drill-core",
                title: "Collect Subsurface Core #(coreSampleCount + 1)",
                detail: "Run articulated rover drill at the next low-slope terrain waypoint.",
                priority: "Science",
                targetEastMeters: 52,
                targetNorthMeters: 38,
                hazardBadge: "Science"
            ))
        }

        return list
    }
}
