import Foundation
import simd

/// The parts of a maneuver node that can be pulled in the view.
public enum NodeHandle: String, CaseIterable, Sendable, Identifiable {
    case prograde, retrograde, normal, antinormal, radialOut, radialIn, time
    public var id: String { rawValue }
    public static let arrows: [NodeHandle] = [.prograde, .retrograde, .normal, .antinormal, .radialOut, .radialIn]
    public var title: String {
        switch self {
        case .prograde: "Prograde"
        case .retrograde: "Retrograde"
        case .normal: "Normal"
        case .antinormal: "Anti-normal"
        case .radialOut: "Radial out"
        case .radialIn: "Radial in"
        case .time: "Time"
        }
    }
    /// The node with one part changed: km/s for the arrows, seconds for the time.
    public func pull(_ n: ManeuverNode, by x: Double) -> ManeuverNode {
        var n = n
        switch self {
        case .prograde: n.prograde += x
        case .retrograde: n.prograde -= x
        case .normal: n.normal += x
        case .antinormal: n.normal -= x
        case .radialOut: n.radial += x
        case .radialIn: n.radial -= x
        case .time: n.time = n.time + x
        }
        return n
    }
    /// Direction in the orbit frame at the node. Zero for the time handle.
    public func direction(in s: StateVector) -> Vec3 {
        let f = ManeuverNode.frame(s)
        switch self {
        case .prograde: return f.prograde
        case .retrograde: return -f.prograde
        case .normal: return f.normal
        case .antinormal: return -f.normal
        case .radialOut: return f.radial
        case .radialIn: return -f.radial
        case .time: return .zero
        }
    }
}

/// What a planned burn will do, worked out in the full field before it is flown.
public struct NodeForecast: Sendable {
    public struct Encounter: Hashable, Sendable { public var body: BodyID; public var altitude: Double; public var time: SimulationTime }
    public var node: ManeuverNode
    /// Ship at the node, before the burn.
    public var state: StateVector
    public var after: OrbitReport
    public var burnTime, budgetLeft: Double
    public var ignition: SimulationTime
    /// Share of the propellant that is on board now.
    public var propellantShare: Double
    /// Path after the burn, around the body that the ship orbits now.
    public var path: [Vec3]
    /// The first other body whose sphere the path enters, with the closest pass.
    public var encounter: Encounter?
    /// True when the path meets the ground.
    public var hits = false
}

extension Simulation {
    /// Flies the plan ahead of time: the coast to the node, the change of velocity, and the path that follows.
    public func forecast(_ n: ManeuverNode, samples: Int = 360) -> NodeForecast {
        let body = Catalog.body(ship.reference), before = coasted(to: n.time)
        var s = before
        s.velocity += n.vector(in: before)
        let after = OrbitReport(local: s, around: ship.reference), burn = specification.burnTime(forDeltaV: n.deltaV, from: ship.propellant)
        let sphere = Ephemeris.sphereOfInfluence[Catalog.position(of: ship.reference)], el = after.elements
        // One turn of a closed orbit, or the way out of an open one.
        let span = el.isBound ? min(el.period, 400 * Astro.day) : min(200 * Astro.day, (sphere.isFinite ? sphere * 1.2 : 6 * Astro.au) / max(s.velocity.length * 0.3, 0.5))
        var f = NodeForecast(node: n, state: before, after: after, burnTime: burn, budgetLeft: deltaVRemaining - n.deltaV, ignition: n.time + -burn / 2, propellantShare: ship.propellant > 0 ? specification.propellant(forDeltaV: n.deltaV, from: ship.propellant) / ship.propellant : 1, path: [s.position])
        var lastAt = n.time
        let home = ship.reference
        _ = NBody.fly(FreeBody(local: s, reference: home), from: n.time, to: n.time + span, skySteps: 6, field: shipField) { t, b, sky in
            let p = b.reference == home ? b.local.position : b.state(in: sky).position - sky[home].position
            if b.reference != home, b.reference != body.parent {
                let h = b.local.position.length - Catalog.body(b.reference).radius
                if f.encounter == nil || f.encounter!.body == b.reference && h < f.encounter!.altitude { f.encounter = .init(body: b.reference, altitude: h, time: t) }
            }
            if t - lastAt >= span / Double(samples) || (p - f.path[f.path.count - 1]).length > p.length * 0.05 { f.path.append(p); lastAt = t }
            if b.local.position.length < Catalog.body(b.reference).radius { f.hits = true; f.path.append(p); return false }
            return f.path.count < samples * 3
        }
        return f
    }
}
