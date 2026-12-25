import Foundation
import simd

/// A place on a body in degrees north and east.
public struct SurfacePoint: Codable, Hashable, Sendable {
    public var latitude, longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
    public init(_ d: Vec3) { (latitude, longitude) = Landmark.latitudeLongitude(d) }
    public init(_ l: Landmark) { latitude = l.latitude; longitude = l.longitude }
    public var direction: Vec3 { Landmark.direction(latitude: latitude, longitude: longitude) }
}

public enum FlightRegime: String, Codable, Sendable {
    case space, atmosphere, nearGround, landed
    public var title: String { switch self { case .space: "Space"; case .atmosphere: "Atmosphere"; case .nearGround: "Near the ground"; case .landed: "Landed" } }
}

/// What the lift engines are doing for the pilot.
public enum SurfaceAssist: Codable, Hashable, Sendable {
    /// Holds a height over the ground, in km, and flies where the pilot points.
    case hover(height: Double)
    case land(SurfacePoint)
    case takeOff
    case ascend(altitude: Double)
    public var title: String {
        switch self { case .hover: "Hover"; case .land: "Landing"; case .takeOff: "Take-off"; case .ascend: "Climb to orbit" }
    }
}

/// Landing gear, touchdown and lift assists. A flight that never comes near the ground keeps none of it.
public struct SurfaceState: Codable, Hashable, Sendable {
    public var gearDown = false
    /// 0 is folded and 1 is locked down.
    public var gearExtension = 0.0
    /// 1 is whole. Hard landings hurt the gear in Full Systems and Hardcore Sim.
    public var gearHealth = 1.0
    public var assist: SurfaceAssist?
    /// Where the ship rests, in body-fixed axes and km.
    public var rest: Vec3?
    /// Attitude while resting, from ship axes to body-fixed axes.
    public var restAttitude: SIMD4<Double>?
    public var touching = false
    /// Seconds the ship has sat still on its gear.
    public var settled = 0.0
    public init() {}
    public var isLanded: Bool { rest != nil }
}

/// Readings for the pilot. They follow from the state, so nothing here is saved.
public struct SurfaceReadings: Sendable, Equatable {
    public var regime = FlightRegime.space
    /// Height in km of the lowest part of the ship over the ground.
    public var clearance = Double.infinity
    /// Height of the ground in km over the mean radius.
    public var ground = 0.0
    /// Speeds over the ground in m/s.
    public var verticalSpeed = 0.0, groundSpeed = 0.0
    public var mach = 0.0
    /// Dynamic pressure in kPa, heating in MW/m² and outside pressure in bar.
    public var dynamicPressure = 0.0, heating = 0.0, pressure = 0.0, airDensity = 0.0
    /// Slope under the ship in degrees.
    public var slope = 0.0
    public var isOverSea = false
    /// Compass heading and the way over the ground, in degrees from north through east.
    public var heading = 0.0, course = 0.0
    public var pitch = 0.0, roll = 0.0
    /// Lift engine output as a share of the most they give, and its direction in ship axes.
    public var lift = 0.0
    public var liftDirection = Vec3.zero
    public var point = SurfacePoint(latitude: 0, longitude: 0)
    /// Outward normal of the ground in the ecliptic frame.
    public var normal = Vec3(0, 0, 1)
    public var isLanded: Bool { regime == .landed }
    public init() {}
}

/// The ground or cloud deck under the ship.
public struct GroundModel: Sendable {
    public let body: Body
    public let field: HeightField?
    public let air: AtmosphereProfile?
    /// Surface flight is worked out below this altitude in km.
    public let ceiling: Double
    /// Giants have no ground. The ship floats at this depth under the 1 bar level, in km.
    public let floor: Double?

    public static func of(_ id: BodyID) -> GroundModel? { table[id] }
    private static let table: [BodyID: GroundModel] = Dictionary(uniqueKeysWithValues: Catalog.bodies.compactMap { b in
        let field = HeightField.of(b.id), air = AtmosphereProfile.of(b.id), giant = [.jupiter, .saturn, .uranus, .neptune].contains(b.id)
        guard field != nil || giant else { return nil }
        let high = field.map { $0.range.upperBound + 2 } ?? 0
        return (b.id, GroundModel(body: b, field: field, air: air, ceiling: max(air?.top ?? 0, min(b.radius * 0.03, 25), high), floor: giant ? air!.scaleHeight * 1.4 : nil))
    })

    /// Height of the ground, or of the 1 bar level of a flattened giant, over the mean radius in km.
    public func height(_ d: Vec3) -> Double {
        if let field { return field.height(d) }
        return body.figure.radius(d) - body.radius
    }
    /// Outward normal of the ground in body-fixed axes, from points a few metres apart.
    public func normal(_ d: Vec3, spacing: Double = 12) -> Vec3 {
        guard let field else { return d }
        let u = d.anyPerpendicular, v = d.cross(u), e = spacing / 1000 / body.radius
        let a = field.height((d + u * e).normalizedOrZero) - field.height((d - u * e).normalizedOrZero), b = field.height((d + v * e).normalizedOrZero) - field.height((d - v * e).normalizedOrZero)
        return (d - u * (a / (2 * e * body.radius)) - v * (b / (2 * e * body.radius))).normalizedOrZero
    }
    /// Slope in degrees at the scale of the landing gear, and how uneven the ground is under it in metres.
    public func flatness(_ d: Vec3) -> (slope: Double, bump: Double, isSea: Bool) {
        guard let field else { return (0, 0, false) }
        let u = d.anyPerpendicular, v = d.cross(u), e = 0.016 / body.radius, c = field.sample(d)
        var h: [Double] = []
        for k in 0..<8 { let a = Double(k) * .pi / 4; h.append(field.sample((d + (u * cos(a) + v * sin(a)) * e).normalizedOrZero).metres) }
        let gx = (0..<8).map { h[$0] * cos(Double($0) * .pi / 4) }.reduce(0, +) / 4 / 16, gy = (0..<8).map { h[$0] * sin(Double($0) * .pi / 4) }.reduce(0, +) / 4 / 16, mean = h.reduce(0, +) / 8
        let bump = max(abs(c.metres - mean), (0..<8).map { abs(h[$0] - mean - 16 * (gx * cos(Double($0) * .pi / 4) + gy * sin(Double($0) * .pi / 4))) }.max()!)
        return (atan(sqrt(gx * gx + gy * gy)).degrees, bump, c.isSea)
    }
    /// The flattest dry spot within a few km of a point. The same point always gives the same spot.
    public func landingSpot(near d: Vec3, reach: Double = 4) -> Vec3 {
        guard field != nil else { return d }
        let u = d.anyPerpendicular, v = d.cross(u), r = body.radius, reach = min(reach, r * 0.08)
        var best = d, least = Double.infinity
        for i in 0..<420 {
            // A sunflower spiral covers the disc evenly.
            let a = Double(i) * 2.399_963, s = reach * sqrt(Double(i) / 420) / r, p = (d + (u * cos(a) + v * sin(a)) * s).normalizedOrZero, f = flatness(p)
            let score = f.slope + f.bump * 5 + (f.isSea ? 200 : 0) + s * r / reach * 2
            if score < least { least = score; best = p }
        }
        return best
    }
}

extension Body {
    /// How far the body bulges at its equator.
    public struct Figure: Sendable {
        public var equatorial, flattening: Double
        /// Distance from the centre to the surface in km along a body-fixed direction.
        public func radius(_ d: Vec3) -> Double {
            let b = equatorial * (1 - flattening), z = d.z * d.z
            return 1 / sqrt((1 - z) / (equatorial * equatorial) + z / (b * b))
        }
    }
    /// Only the fast-spinning gas giants are flattened enough to see.
    public var figure: Figure {
        switch id {
        case .jupiter: Figure(equatorial: 71_492, flattening: 0.064_87)
        case .saturn: Figure(equatorial: 60_268, flattening: 0.097_96)
        default: Figure(equatorial: radius, flattening: 0)
        }
    }
}
