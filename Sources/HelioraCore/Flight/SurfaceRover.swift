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
        let maxSpeed = 14.0 // m/s (~50 km/h)
        let accel = 6.5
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
