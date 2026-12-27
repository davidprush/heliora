import Foundation
import simd

/// Seven fictional stations of 2549 across Earth/Luna, Mars/Phobos, Ceres, and Europa/Titan.
/// Their orbits are exact circles that follow from the clock alone.
public enum StationID: String, Codable, CaseIterable, Sendable, Identifiable {
    case meridianDock, seleneGateway, aresSpire, phobosAnchor, ceresFoundry, europaRelay, titanOrbital
    public var id: String { rawValue }
    public var station: Station { Station.table[StationID.allCases.firstIndex(of: self)!] }
    public var name: String { station.name }
}

public struct Station: Sendable, Identifiable {
    public let id: StationID
    public let name: String
    public let body: BodyID
    /// Height over the mean radius in km, tilt against the equator and direction of the node in degrees, and angle along the orbit at J2000.
    public let altitude, inclination, node, phase: Double
    /// One sentence on what it is for.
    public let summary: String
    /// Largest distance of any part from the centre, in km.
    public let extent: Double
    /// Centrifuge rotation speed in radians per second (0 for non-spinning structures).
    public let spinRate: Double

    public static let table: [Station] = [
        Station(id: .meridianDock, name: "Meridian Orbital Dock", body: .earth, altitude: 540, inclination: 33, node: 216, phase: 10, summary: "Shipyard and home port of ISV Meridian, with a spinning crew ring.", extent: 0.105, spinRate: 0.24),
        Station(id: .seleneGateway, name: "Selene Gateway", body: .moon, altitude: 130, inclination: 24, node: 110, phase: 200, summary: "Transfer station for the lunar bases, with tank farms along its truss.", extent: 0.080, spinRate: 0.0),
        Station(id: .aresSpire, name: "Ares Spire", body: .mars, altitude: 460, inclination: 22, node: 75, phase: 90, summary: "A tall counterweighted spire that serves the Martian settlements.", extent: 0.120, spinRate: 0.12),
        Station(id: .phobosAnchor, name: "Phobos Tether Anchor", body: .mars, altitude: 680, inclination: 1.1, node: 42, phase: 135, summary: "Low-gravity Mars transfer depot tethered above Stickney Crater.", extent: 0.075, spinRate: 0.15),
        Station(id: .ceresFoundry, name: "Ceres Belt Station", body: .ceres, altitude: 160, inclination: 0.5, node: 0, phase: 185, summary: "Main-belt propellant depot with twin counter-rotating centrifuge rings.", extent: 0.115, spinRate: 0.28),
        Station(id: .europaRelay, name: "Europa Iceport", body: .europa, altitude: 240, inclination: 18, node: 310, phase: 55, summary: "Radiation-shielded Jovian science station with illuminated habitat torus.", extent: 0.110, spinRate: 0.20),
        Station(id: .titanOrbital, name: "Titan Skyhook", body: .titan, altitude: 790, inclination: 6, node: 0, phase: 185, summary: "Cryogenic hydrocarbon depot and outer-system waypoint above Kraken Mare.", extent: 0.118, spinRate: 0.18)
    ]

    /// Where the docking port sits in station axes, in km. It faces along +x, the direction of travel.
    public static let port = Vec3(0.032, 0, 0)
    /// Distance from the ship's centre to the docking ring on its nose, in km.
    public static let noseReach = 0.030
    /// Closest the ship's centre may come to the station's axis behind the port, in km.
    static let keepOut = 0.024

    public var radius: Double { Catalog.body(body).radius + altitude }
    public var period: Double { 2 * .pi * sqrt(radius * radius * radius / Catalog.body(body).mu) }
    /// Direction of the orbit's axis.
    public var normal: Vec3 {
        let pole = Catalog.body(body).pole, u = pole.anyPerpendicular, v = pole.cross(u), a = node.radians, i = inclination.radians
        return (pole * cos(i) + (u * cos(a) + v * sin(a)) * sin(i)).normalizedOrZero
    }
    /// Position and velocity around its body.
    public func local(at t: SimulationTime) -> StateVector {
        let n = normal, u = n.anyPerpendicular, v = n.cross(u), r = radius, rate = sqrt(Catalog.body(body).mu / (r * r * r))
        let turns = (t.seconds * rate / (2 * .pi) + phase / 360).truncatingRemainder(dividingBy: 1), a = turns * 2 * .pi
        let out = u * cos(a) + v * sin(a)
        return StateVector(position: out * r, velocity: (v * cos(a) - u * sin(a)) * (rate * r))
    }
    /// Rotates station axes to ecliptic axes: +x ahead, +y to the left, +z away from the body.
    public func attitude(at t: SimulationTime) -> simd_quatd {
        let s = local(at: t)
        return .looking(along: s.velocity.normalizedOrZero, up: s.position.normalizedOrZero)
    }
    /// Turn rate that keeps the station level, in radians per second and ecliptic axes.
    public var turnRate: Vec3 { normal * (2 * .pi / period) }
    /// The ship's centre when it is docked, around the station's body.
    public func berth(at t: SimulationTime) -> StateVector {
        let s = local(at: t), arm = attitude(at: t).act(Station.port + Vec3(Station.noseReach, 0, 0))
        return StateVector(position: s.position + arm, velocity: s.velocity + turnRate.cross(arm))
    }
    /// A point on the approach axis, at a distance from the port in km.
    public func approachPoint(_ distance: Double, at t: SimulationTime) -> StateVector {
        let s = local(at: t), arm = attitude(at: t).act(Station.port + Vec3(Station.noseReach + distance, 0, 0))
        return StateVector(position: s.position + arm, velocity: s.velocity + turnRate.cross(arm))
    }
    /// Attitude of a docked ship: nose into the port, with the same side up as the station.
    public func berthAttitude(at t: SimulationTime) -> simd_quatd {
        let s = local(at: t)
        return .looking(along: -s.velocity.normalizedOrZero, up: s.position.normalizedOrZero)
    }
    /// Strobe beacon intensity (0...1) at wall-clock seconds, with distinct cadence per station.
    public func strobe(clock: Double) -> Double {
        let idx = Double(StationID.allCases.firstIndex(of: id) ?? 0)
        let phase = (clock * 0.85 + idx * 0.23).truncatingRemainder(dividingBy: 1)
        return phase < 0.08 || (phase > 0.16 && phase < 0.22) ? 1.0 : 0.08
    }
}
