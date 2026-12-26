import Foundation
import simd

/// A small body in free fall: its state around the body whose gravity rules there.
public struct FreeBody: Codable, Hashable, Sendable {
    public var local: StateVector
    public var reference: BodyID
    public init(local: StateVector, reference: BodyID) { self.local = local; self.reference = reference }
    public func state(in sky: EphemerisSnapshot) -> StateVector { sky[reference] + local }
}

/// Free flight in the pull of every body at once. Forecasts, corrections and probes use it, and it follows the same law as the ship.
public enum NBody {
    /// Pull at a point beside the reference body, in axes that fall with that body. The direct pull of one body can be left out.
    public static func gravity(at local: Vec3, bodies: [StateVector], reference: Int, without skip: Int? = nil) -> Vec3 { gravity(at: local, bodies: bodies, reference: reference, without: skip, field: nil) }
    /// The same with the small forces on a craft.
    static func gravity(at local: Vec3, bodies: [StateVector], reference: Int, without skip: Int?, field: ForceField?) -> Vec3 {
        let origin = bodies[reference].position, point = origin + local
        var g = Vec3.zero
        for (i, body) in Catalog.pulls.enumerated() {
            if i == reference {
                if i != skip { let r = local.length; g -= body.mu / (r * r * r) * local }
                continue
            }
            let e = bodies[i].position - origin, el = e.length
            g -= body.mu / (el * el * el) * e
            if i != skip { let d = bodies[i].position - point, dl = max(d.length, body.radius * 0.5); g += body.mu / (dl * dl * dl) * d }
        }
        if let field { g += field.acceleration(at: local, bodies: bodies, reference: reference, without: skip) }
        return g
    }

    /// A step short enough for the pull at this place.
    public static func naturalStep(_ b: FreeBody, in sky: EphemerisSnapshot, fineness: Double = 0.04) -> Double {
        let point = b.state(in: sky), home = Catalog.position(of: b.reference)
        var h = Double.infinity
        for (i, body) in Catalog.pulls.enumerated() {
            let d = sky.states[i].position - point.position, r = max(d.length, body.radius * 0.5), v = max((sky.states[i].velocity - point.velocity).length, sqrt(body.mu / r))
            guard i != home else { h = min(h, fineness * min(sqrt(r * r * r / body.mu), b.reference == .sol ? .infinity : 2 * r / v)); continue }
            let near = Ephemeris.sphereOfInfluence[i] * 4
            guard near.isFinite else { continue }
            h = min(h, r < near ? fineness * r / v : (r - near + fineness * near) / v)
        }
        return max(h, 0.05)
    }

    /// One fourth-order step.
    static func step(_ s: StateVector, reference: Int, sky: EphemerisSnapshot, seconds h: Double, without skip: Int? = nil, field: ForceField? = nil) -> StateVector {
        let middle = sky.advanced(by: h / 2), end = sky.advanced(by: h)
        func a(_ p: Vec3, _ b: [StateVector]) -> Vec3 { gravity(at: p, bodies: b, reference: reference, without: skip, field: field) }
        let k1v = a(s.position, sky.states), k1p = s.velocity
        let k2v = a(s.position + k1p * (h / 2), middle), k2p = s.velocity + k1v * (h / 2)
        let k3v = a(s.position + k2p * (h / 2), middle), k3p = s.velocity + k2v * (h / 2)
        let k4v = a(s.position + k3p * h, end), k4p = s.velocity + k3v * h
        return StateVector(position: s.position + (k1p + (k2p + k3p) * 2 + k4p) * (h / 6), velocity: s.velocity + (k1v + (k2v + k3v) * 2 + k4v) * (h / 6))
    }

    /// Changes the reference to the body that rules here now, with the same margin as the ship.
    static func settle(_ b: inout FreeBody, in sky: EphemerisSnapshot, without skip: BodyID? = nil) {
        let state = b.state(in: sky), ruler = sky.dominantBody(at: state.position)
        guard ruler != b.reference, ruler != skip else { return }
        if ruler == Catalog.body(b.reference).parent, b.local.position.length < Ephemeris.sphereOfInfluence[Catalog.position(of: b.reference)] * 1.02 { return }
        b = FreeBody(local: state - sky[ruler], reference: ruler)
    }

    /// Flies on to a date. The visitor sees every step and can end the flight early.
    /// A preview may keep one sky for several steps, up to ten minutes, and carry the bodies on in straight lines between.
    public static func fly(_ start: FreeBody, from t0: SimulationTime, to t1: SimulationTime, without skip: BodyID? = nil, fineness: Double = 0.04, skySteps: Int = 1, visit: ((SimulationTime, FreeBody, EphemerisSnapshot) -> Bool)? = nil) -> FreeBody {
        fly(start, from: t0, to: t1, without: skip, fineness: fineness, skySteps: skySteps, field: nil, visit: visit)
    }
    /// The same with the small forces of a set of perturbations on a craft.
    public static func fly(_ start: FreeBody, from t0: SimulationTime, to t1: SimulationTime, perturbed p: Perturbations, craft: CraftSurface, fineness: Double = 0.02, visit: ((SimulationTime, FreeBody, EphemerisSnapshot) -> Bool)? = nil) -> FreeBody {
        fly(start, from: t0, to: t1, fineness: fineness, field: ForceField(p, craft), visit: visit)
    }
    static func fly(_ start: FreeBody, from t0: SimulationTime, to t1: SimulationTime, without skip: BodyID? = nil, fineness: Double = 0.04, skySteps: Int = 1, field: ForceField?, visit: ((SimulationTime, FreeBody, EphemerisSnapshot) -> Bool)? = nil) -> FreeBody {
        var b = start, t = t0, sky = EphemerisSnapshot(time: t0), exact = sky, held = 0
        let left = skip.map { Catalog.position(of: $0) }
        for _ in 0..<60_000 {
            let rest = t1 - t
            guard rest > 1e-6 else { break }
            let h = min(rest, naturalStep(b, in: sky, fineness: fineness))
            b.local = step(b.local, reference: Catalog.position(of: b.reference), sky: sky, seconds: h, without: left, field: field)
            t = t + h; held += 1
            if held < skySteps, t - exact.time < 600 { sky = exact.drifted(to: t) } else { sky = EphemerisSnapshot(time: t); exact = sky; held = 0 }
            settle(&b, in: sky, without: skip)
            if let visit, !visit(t, b, sky) { break }
        }
        return b
    }
}

extension Kepler {
    /// The velocity at a place that leaves a body with the given velocity far away.
    public static func escapeVelocity(at r: Vec3, excess: Vec3, mu: Double) -> Vec3 {
        let v = excess.length, s = excess.normalizedOrZero, out = r.normalizedOrZero
        guard v > 1e-9 else { return out * sqrt(2 * mu / r.length) }
        let c = max(1 + out.dot(s), 1e-6), D = sqrt(1 + 4 * mu / (r.length * v * v * c))
        return (s * (D + 1) + out * (D - 1)) * (v / 2)
    }
}
