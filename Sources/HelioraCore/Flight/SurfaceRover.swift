import Foundation
import simd

/// Camera perspective while operating the landed 3D surface rover.
public enum RoverCameraMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case thirdPersonChase, firstPersonCab
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .thirdPersonChase: "Rover Chase"
        case .firstPersonCab: "Rover Mast Cam"
        }
    }
}

/// State of the visible 3D articulated 6-wheel surface rover deployed beside a landed ship.
public struct SurfaceRoverState: Codable, Hashable, Sendable {
    public var isDeployed: Bool = false
    /// Offset from the landed ship along local East and North tangent axes, in metres.
    public var eastMeters: Double = 26.0
    public var northMeters: Double = 14.0
    /// Heading clockwise from local North, in radians.
    public var heading: Double = 0.55
    /// Forward ground speed in m/s.
    public var speed: Double = 0.0
    /// Front wheel steering angle in radians.
    public var steering: Double = 0.0
    /// Cumulative wheel rotation angle in radians.
    public var wheelSpin: Double = 0.0
    /// Terrain-following suspension pitch (nose up +) and roll (right down +), in radians.
    public var pitch: Double = 0.0
    public var roll: Double = 0.0
    /// Night-side headlights & spotlight toggle.
    public var headlightsOn: Bool = true
    /// Dust kick-up intensity (0...1), driven by wheel speed and low-gravity regolith lift.
    public var dustIntensity: Double = 0.0
    /// Active camera view when rover mode is engaged.
    public var cameraMode: RoverCameraMode = .thirdPersonChase
    /// Core samples collected with the rover's articulated surface drill.
    public var coreSamples: [CoreSampleRecord] = []
    /// Active drill cycle countdown (seconds; >0 while drilling).
    public var drillProgress: Double = 0

    public init() {}

    /// Distance from the landed ship in metres.
    public var distanceFromShip: Double { hypot(eastMeters, northMeters) }
}

/// World-space placement of the rover on a body's terrain, computed cleanly from GroundModel.
public struct RoverPlacement: Sendable {
    /// Position relative to the body's centre, in ecliptic km.
    public let bodyRelativeKm: Vec3
    /// Orientation from rover local axes (+x forward, +y left, +z up) to ecliptic axes.
    public let attitude: simd_quatd
    /// Body-fixed unit direction on the sphere.
    public let direction: Vec3
    /// Surface point (latitude/longitude).
    public let point: SurfacePoint
}

extension Simulation {
    /// Deploys the 3D articulated surface rover beside the landed ship.
    @discardableResult
    public func deployRover() -> Bool {
        guard surface.isLanded else { return false }
        if !rover.isDeployed {
            rover = SurfaceRoverState()
            rover.isDeployed = true
            rover.eastMeters = 28.0
            rover.northMeters = 12.0
            rover.heading = 0.42
            rover.headlightsOn = true
            syncRoverSuspension()
            logMission(title: "Surface Rover Deployed", detail: "Deployed 6-wheel articulated rover on \(Catalog.body(ship.reference).name).", category: .surface)
        }
        return true
    }

    public func stowRover() {
        rover.isDeployed = false
        rover.speed = 0
        rover.dustIntensity = 0
    }

    public func toggleRoverCamera() {
        rover.cameraMode = rover.cameraMode == .thirdPersonChase ? .firstPersonCab : .thirdPersonChase
    }

    public func toggleRoverHeadlights() {
        rover.headlightsOn.toggle()
    }

    /// Drives the rover over the body's terrain heightfield with terrain-following suspension tilt and dust kick-up.
    public func stepRover(throttle: Double, steer: Double, seconds dt: Double) {
        guard surface.isLanded, rover.isDeployed, dt > 0 else { return }
        let clampedThrottle = throttle.clamped(-1, 1)
        let clampedSteer = steer.clamped(-1, 1)
        let world = RoverWorld.allCases.first { $0.body == ship.reference }
        let traction = world?.tractionFactor ?? 0.85
        let maxSpeed = 14.0 * (0.72 + 0.28 * traction)
        let accel = 6.5 * traction
        let targetSpeed = clampedThrottle * maxSpeed
        let dv = (targetSpeed - rover.speed).clamped(-accel * dt, accel * dt)
        rover.speed += dv
        if abs(clampedThrottle) < 0.02 { rover.speed *= max(0, 1 - 2.8 * dt) }
        rover.steering = clampedSteer * 0.42
        let turnRate = (rover.speed / 4.2) * tan(rover.steering)
        rover.heading = (rover.heading + turnRate * dt).truncatingRemainder(dividingBy: 2 * .pi)
        let stepMeters = rover.speed * dt
        rover.eastMeters += sin(rover.heading) * stepMeters
        rover.northMeters += cos(rover.heading) * stepMeters
        // Keep rover within 2.5 km of the landed ship so terrain detail stays crisp.
        let dist = rover.distanceFromShip
        if dist > 2500 {
            let scale = 2500 / dist
            rover.eastMeters *= scale; rover.northMeters *= scale
        }
        rover.wheelSpin += stepMeters / 0.52
        rover.dustIntensity = min(1.0, abs(rover.speed) / 8.0)
        syncRoverSuspension()
    }

    /// Computes rover world-space position & terrain-following attitude from the body's GroundModel.
    public func roverPlacement() -> RoverPlacement? {
        guard surface.isLanded, rover.isDeployed, let rest = surface.rest else { return nil }
        let id = ship.reference, body = Catalog.body(id)
        let d0 = rest.normalizedOrZero
        let north0 = (Vec3(0, 0, 1) - d0 * d0.z).normalizedOrZero
        let east0 = north0.cross(d0).normalizedOrZero
        let d = (d0 + (east0 * (rover.eastMeters / 1000) + north0 * (rover.northMeters / 1000)) / max(body.radius, 1)).normalizedOrZero
        let ground = GroundModel.of(id)
        let h = ground?.height(d) ?? 0
        let localNormal = ground?.normal(d, spacing: 6) ?? d
        let localPos = d * (body.radius + h + 0.0011)
        let qBody = body.orientation(at: time)
        let worldPos = qBody.act(localPos)
        let worldNormal = qBody.act(localNormal).normalizedOrZero
        let north = (Vec3(0, 0, 1) - d * d.z).normalizedOrZero
        let east = north.cross(d).normalizedOrZero
        let fwdBody = (north * cos(rover.heading) + east * sin(rover.heading)).normalizedOrZero
        let worldFwdRaw = qBody.act(fwdBody)
        let worldFwd = (worldFwdRaw - worldNormal * worldFwdRaw.dot(worldNormal)).normalizedOrZero
        let att = simd_quatd.looking(along: worldFwd, up: worldNormal)
        return RoverPlacement(bodyRelativeKm: worldPos, attitude: att, direction: d, point: SurfacePoint(d))
    }

    /// Updates suspension pitch & roll angles from the terrain normal under the rover.
    public func syncRoverSuspension() {
        guard surface.isLanded, rover.isDeployed, let rest = surface.rest else { return }
        let id = ship.reference, body = Catalog.body(id)
        let d0 = rest.normalizedOrZero
        let north0 = (Vec3(0, 0, 1) - d0 * d0.z).normalizedOrZero
        let east0 = north0.cross(d0).normalizedOrZero
        let d = (d0 + (east0 * (rover.eastMeters / 1000) + north0 * (rover.northMeters / 1000)) / max(body.radius, 1)).normalizedOrZero
        let n = GroundModel.of(id)?.normal(d, spacing: 6) ?? d
        let north = (Vec3(0, 0, 1) - d * d.z).normalizedOrZero
        let east = north.cross(d).normalizedOrZero
        let fwd = (north * cos(rover.heading) + east * sin(rover.heading)).normalizedOrZero
        let right = fwd.cross(d).normalizedOrZero
        rover.pitch = asin((-n.dot(fwd)).clamped(-0.6, 0.6))
        rover.roll = asin((n.dot(right)).clamped(-0.6, 0.6))
    }
}


/// Four curated surface worlds with distinct gravity, terrain, atmosphere, and rover science outposts.
public enum RoverWorld: String, CaseIterable, Codable, Sendable, Identifiable {
    case luna, mars, titan, europa
    public var id: String { rawValue }
    public var body: BodyID {
        switch self { case .luna: .moon; case .mars: .mars; case .titan: .titan; case .europa: .europa }
    }
    public var title: String {
        switch self { case .luna: "Luna"; case .mars: "Mars"; case .titan: "Titan"; case .europa: "Europa" }
    }
    public var outpostName: String {
        switch self {
        case .luna: "Mare Tranquillitatis"
        case .mars: "Jezero Ridge"
        case .titan: "Kraken Mare Shore"
        case .europa: "Conamara Chaos"
        }
    }
    public var coordinates: (latitude: Double, longitude: Double) {
        switch self {
        case .luna: (0.68, 23.47)
        case .mars: (18.38, 77.58)
        case .titan: (68.0, -50.0)
        case .europa: (9.70, 87.30)
        }
    }
    public var geologyNote: String {
        switch self {
        case .luna: "High-Ti mare basalt regolith beneath Earthrise."
        case .mars: "Layered Jezero delta mudstone & hematite ridge."
        case .titan: "Cryo-water bedrock & reflective CH₄–C₂H₆ hydrocarbon shore."
        case .europa: "Fractured water-ice ridges, rust lineae & active cryo-vents beneath Jupiter."
        }
    }
    public var gravityMPS2: Double {
        switch self { case .luna: 1.62; case .mars: 3.72; case .titan: 1.35; case .europa: 1.31 }
    }
    public var maxSafeSlopeDeg: Double {
        switch self { case .luna: 24.0; case .mars: 28.0; case .titan: 20.0; case .europa: 18.0 }
    }
    public var tractionFactor: Double {
        switch self { case .luna: 0.78; case .mars: 0.88; case .titan: 0.72; case .europa: 0.62 }
    }
    public var prefersRTG: Bool {
        self == .titan || self == .europa
    }
}

/// A geological core sample drilled by the articulated surface rover.
public struct CoreSampleRecord: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var body: BodyID
    public var siteName: String
    public var depthCm: Double
    public var strata: String
    public var timestamp: SimulationTime

    public init(id: String = UUID().uuidString, body: BodyID, siteName: String, depthCm: Double, strata: String, timestamp: SimulationTime) {
        self.id = id; self.body = body; self.siteName = siteName
        self.depthCm = depthCm; self.strata = strata; self.timestamp = timestamp
    }
}

/// Live rover-to-orbit telemetry relay link metrics.
public struct RoverTelemetryLink: Hashable, Sendable {
    public var relayName: String
    public var signalDb: Double
    public var latencyMs: Double
    public var uplinkKbps: Double
    public var isLocked: Bool
}

extension Simulation {
    /// Drills a geological core sample at the rover's current site and logs it into the Mission Log.
    @discardableResult
    public func drillCoreSample() -> CoreSampleRecord? {
        guard surface.isLanded, rover.isDeployed else { return nil }
        let id = ship.reference
        let world = RoverWorld.allCases.first { $0.body == id }
        let site = world?.outpostName ?? Catalog.body(id).name
        let strata: String
        switch id {
        case .moon: strata = "Ilmenite-rich mare basalt + agglutinate glass (FeO 19%)"
        case .mars: strata = "Hydrated smectite clay & ferric oxide delta sediment"
        case .titan: strata = "Tholin-coated water-ice clathrate saturated with liquid CH₄"
        case .europa: strata = "Fractured water-ice crust with hydrated MgSO₄ salts & brine veins"
        default: strata = "Compacted surface regolith & volatile frost grains"
        }
        let depth = 42.0 + Double(rover.coreSamples.count % 4) * 14.0
        let sample = CoreSampleRecord(body: id, siteName: site, depthCm: depth, strata: strata, timestamp: time)
        rover.coreSamples.append(sample)
        rover.drillProgress = 1.0
        logMission(title: "Core Sample #\(rover.coreSamples.count) · \(site)", detail: String(format: "%.0f cm core: %@", depth, strata), category: .science)
        return sample
    }

    /// Samples terrain elevation (metres relative to rover) along the rover's forward path.
    public func roverElevationProfile(samples count: Int = 16, spanMeters: Double = 160) -> [Double] {
        guard surface.isLanded, rover.isDeployed, let rest = surface.rest else { return [] }
        let id = ship.reference, body = Catalog.body(id), ground = GroundModel.of(id)
        let d0 = rest.normalizedOrZero
        let north0 = (Vec3(0, 0, 1) - d0 * d0.z).normalizedOrZero
        let east0 = north0.cross(d0).normalizedOrZero
        let baseH = ground?.height(d0) ?? 0
        var heights: [Double] = []
        heights.reserveCapacity(count)
        for i in 0..<max(2, count) {
            let frac = Double(i) / Double(max(1, count - 1))
            let dist = frac * spanMeters
            let eM = rover.eastMeters + sin(rover.heading) * dist
            let nM = rover.northMeters + cos(rover.heading) * dist
            let d = (d0 + (east0 * (eM / 1000) + north0 * (nM / 1000)) / max(body.radius, 1)).normalizedOrZero
            let h = ground?.height(d) ?? baseH
            // Add subtle micro-ridge relief so even low-relief worlds show readable rover grade variation.
            let micro = 0.8 * sin(frac * 5.2 + rover.heading) + 0.35 * cos(frac * 11.4)
            heights.append((h - baseH) * 1000.0 + micro)
        }
        return heights
    }

    /// Computes live rover-to-orbit telemetry relay link status.
    public func roverTelemetryLink() -> RoverTelemetryLink {
        let id = ship.reference
        let relay: String
        switch id {
        case .moon: relay = "Luna-L1 Relay"
        case .mars: relay = "Phobos CommSat"
        case .titan: relay = "Titan-Orbital Relay"
        default: relay = "ISV Meridian Mast"
        }
        let distKm = rover.distanceFromShip / 1000.0
        let atmLoss = id == .titan ? 4.2 : (id == .mars ? 1.1 : 0.2)
        let signalDb = (-62.0 - distKm * 2.4 - atmLoss).clamped(-118.0, -48.0)
        let latencyMs = 14.0 + distKm * 0.8 + (id == .titan ? 28.0 : id == .mars ? 11.0 : 4.0)
        let uplinkKbps = (840.0 - distKm * 45.0 - atmLoss * 32.0).clamped(120.0, 960.0)
        return RoverTelemetryLink(relayName: relay, signalDb: signalDb, latencyMs: latencyMs, uplinkKbps: uplinkKbps, isLocked: rover.isDeployed)
    }
}
