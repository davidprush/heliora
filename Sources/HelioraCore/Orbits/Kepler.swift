import Foundation
import simd

public struct StateVector: Codable, Hashable, Sendable {
    public var position: Vec3
    public var velocity: Vec3
    public init(position: Vec3 = .zero, velocity: Vec3 = .zero) { self.position = position; self.velocity = velocity }
    public static func + (a: StateVector, b: StateVector) -> StateVector { .init(position: a.position + b.position, velocity: a.velocity + b.velocity) }
    public static func - (a: StateVector, b: StateVector) -> StateVector { .init(position: a.position - b.position, velocity: a.velocity - b.velocity) }
}

/// Osculating conic around one body. Angles are radians, distances kilometres.
public struct OrbitalElements: Codable, Hashable, Sendable {
    public var semiMajorAxis: Double
    public var eccentricity: Double
    public var inclination: Double
    public var ascendingNode: Double
    public var argumentOfPeriapsis: Double
    public var trueAnomaly: Double
    public var mu: Double

    public init(semiMajorAxis: Double, eccentricity: Double, inclination: Double, ascendingNode: Double, argumentOfPeriapsis: Double, trueAnomaly: Double, mu: Double) {
        self.semiMajorAxis = semiMajorAxis; self.eccentricity = eccentricity; self.inclination = inclination
        self.ascendingNode = ascendingNode; self.argumentOfPeriapsis = argumentOfPeriapsis; self.trueAnomaly = trueAnomaly; self.mu = mu
    }

    public init(state: StateVector, mu: Double) {
        let r = state.position, v = state.velocity, rl = max(r.length, 1e-9)
        let h = r.cross(v), n = Vec3(-h.y, h.x, 0)
        let eVec = v.cross(h) / mu - r / rl, e = eVec.length
        let energy = v.lengthSquared / 2 - mu / rl
        semiMajorAxis = abs(energy) < 1e-14 ? .infinity : -mu / (2 * energy)
        eccentricity = e
        inclination = acos((h.z / max(h.length, 1e-300)).clamped(-1, 1))
        let flat = n.length < 1e-9 * max(h.length, 1e-300), round = e < 1e-9
        let node = flat ? Vec3(1, 0, 0) : n.normalizedOrZero
        ascendingNode = flat ? 0 : atan2(n.y, n.x).wrappedAngle
        let hHat = h.normalizedOrZero
        func angle(from a: Vec3, to b: Vec3) -> Double { atan2(a.cross(b).dot(hHat), a.dot(b)).wrappedAngle }
        argumentOfPeriapsis = round ? 0 : angle(from: node, to: eVec)
        trueAnomaly = angle(from: round ? node : eVec, to: r)
        self.mu = mu
    }

    public var isBound: Bool { eccentricity < 1 && semiMajorAxis > 0 && semiMajorAxis.isFinite }
    public var semiLatusRectum: Double { semiMajorAxis * (1 - eccentricity * eccentricity) }
    public var periapsis: Double { semiMajorAxis * (1 - eccentricity) }
    public var apoapsis: Double { isBound ? semiMajorAxis * (1 + eccentricity) : .infinity }
    public var period: Double { isBound ? 2 * .pi * sqrt(semiMajorAxis * semiMajorAxis * semiMajorAxis / mu) : .infinity }
    /// The largest true anomaly an open orbit can reach.
    public var asymptote: Double { eccentricity > 1 ? acos(-1 / eccentricity) : .pi }

    public var meanAnomaly: Double {
        if isBound {
            let E = 2 * atan2(sqrt(1 - eccentricity) * sin(trueAnomaly / 2), sqrt(1 + eccentricity) * cos(trueAnomaly / 2))
            return (E - eccentricity * sin(E)).wrappedAngle
        }
        let t = (sqrt((eccentricity - 1) / (eccentricity + 1)) * tan(trueAnomaly / 2)).clamped(-0.999_999_999, 0.999_999_999)
        let F = 2 * atanh(t)
        return eccentricity * sinh(F) - F
    }

    public var timeToPeriapsis: Double {
        let n = sqrt(mu / abs(semiMajorAxis * semiMajorAxis * semiMajorAxis))
        return isBound ? (2 * .pi - meanAnomaly) / n : -meanAnomaly / n
    }
    public var timeToApoapsis: Double {
        guard isBound else { return .infinity }
        return (.pi - meanAnomaly).wrappedAngle / sqrt(mu / (semiMajorAxis * semiMajorAxis * semiMajorAxis))
    }

    /// Perifocal axes (towards periapsis, and 90 degrees ahead in the direction of travel).
    public var basis: (p: Vec3, q: Vec3) {
        let cO = cos(ascendingNode), sO = sin(ascendingNode), ci = cos(inclination), si = sin(inclination)
        let cw = cos(argumentOfPeriapsis), sw = sin(argumentOfPeriapsis)
        return (Vec3(cO * cw - sO * sw * ci, sO * cw + cO * sw * ci, sw * si), Vec3(-cO * sw - sO * cw * ci, -sO * sw + cO * cw * ci, cw * si))
    }

    public func position(atTrueAnomaly nu: Double) -> Vec3 {
        let r = semiLatusRectum / (1 + eccentricity * cos(nu)), (p, q) = basis
        return r * (cos(nu) * p + sin(nu) * q)
    }

    public var state: StateVector {
        let k = sqrt(mu / semiLatusRectum), (p, q) = basis
        return StateVector(position: position(atTrueAnomaly: trueAnomaly), velocity: k * (-sin(trueAnomaly) * p + (eccentricity + cos(trueAnomaly)) * q))
    }
}

public enum Kepler {
    /// Solves M = E - e sin E.
    public static func eccentricAnomaly(mean: Double, eccentricity e: Double) -> Double {
        let M = remainder(mean, 2 * .pi)
        var E = e < 0.8 ? M + e * sin(M) : (M < 0 ? -Double.pi : Double.pi)
        for _ in 0..<30 {
            let step = (E - e * sin(E) - M) / (1 - e * cos(E))
            E -= step
            if abs(step) < 1e-13 { break }
        }
        return E
    }

    static func stumpff(_ z: Double) -> (c: Double, s: Double) {
        if z > 1e-6 { let q = sqrt(z); return ((1 - cos(q)) / z, (q - sin(q)) / (q * z)) }
        if z < -1e-6 { let q = sqrt(-z); return ((cosh(q) - 1) / -z, (sinh(q) - q) / (q * -z)) }
        return (0.5 - z / 24, 1.0 / 6 - z / 120)
    }

    /// Two-body motion for any conic, by universal variables. The bracketed Newton search always converges.
    public static func propagate(_ s: StateVector, mu: Double, seconds dt: Double) -> StateVector {
        guard dt != 0 else { return s }
        let r0 = s.position.length, v2 = s.velocity.lengthSquared, rv = s.position.dot(s.velocity)
        let alpha = 2 / r0 - v2 / mu, root = sqrt(mu)
        var t = dt
        if alpha > 0 { t = remainder(dt, 2 * .pi / (root * pow(alpha, 1.5))) }
        func evaluate(_ x: Double) -> (f: Double, r: Double) {
            let z = alpha * x * x, (c, sN) = stumpff(z)
            let f = rv / root * x * x * c + (1 - alpha * r0) * x * x * x * sN + r0 * x - root * t
            return (f, rv / root * x * (1 - z * sN) + (1 - alpha * r0) * x * x * c + r0)
        }
        var x: Double
        if alpha > 0 { x = root * t * alpha } else {
            let a = 1 / min(alpha, -1e-12), sign: Double = t < 0 ? -1 : 1
            let inner = -2 * mu * alpha * t / (rv + sign * sqrt(-mu * a) * (1 - r0 * alpha))
            x = inner > 0 ? sign * sqrt(-a) * log(inner) : root * t / r0
        }
        if !x.isFinite { x = root * t / r0 }
        // The equation is monotonic in x because r > 0, so a bracket always exists.
        var lo = min(0, x), hi = max(0, x), width = max(abs(x), 1e-3)
        while evaluate(lo).f > 0 { lo -= width; width *= 2 }
        while evaluate(hi).f < 0 { hi += width; width *= 2 }
        for _ in 0..<80 {
            let (f, r) = evaluate(x)
            if f > 0 { hi = x } else { lo = x }
            var next = x - f / r
            if !(next > lo && next < hi) { next = (lo + hi) / 2 }
            if abs(next - x) <= 1e-13 * max(1, abs(x)) { x = next; break }
            x = next
        }
        let z = alpha * x * x, (c, sN) = stumpff(z)
        let f = 1 - x * x / r0 * c, g = t - x * x * x / root * sN
        let r = f * s.position + g * s.velocity, rl = r.length
        let fd = root / (rl * r0) * x * (z * sN - 1), gd = 1 - x * x / rl * c
        return StateVector(position: r, velocity: fd * s.position + gd * s.velocity)
    }

    /// Lambert's problem without full revolutions: the velocities that join two points in a given time.
    public static func lambert(from r1: Vec3, to r2: Vec3, seconds: Double, mu: Double, normal: Vec3 = Vec3(0, 0, 1)) -> (departure: Vec3, arrival: Vec3)? {
        let a = r1.length, b = r2.length
        guard seconds > 0, a > 0, b > 0 else { return nil }
        let cosine = (r1.dot(r2) / (a * b)).clamped(-1, 1)
        var angle = acos(cosine)
        if r1.cross(r2).dot(normal) < 0 { angle = 2 * .pi - angle }
        let A = sin(angle) * sqrt(a * b / (1 - cosine))
        guard abs(A) > 1e-6 * sqrt(a * b), A.isFinite else { return nil }
        func y(_ z: Double) -> Double { let (c, s) = stumpff(z); return a + b + A * (z * s - 1) / sqrt(c) }
        func time(_ z: Double) -> Double? {
            let (c, s) = stumpff(z), yz = y(z)
            guard yz > 0, c > 0 else { return nil }
            return (pow(yz / c, 1.5) * s + A * sqrt(yz)) / sqrt(mu)
        }
        // Flight time grows with z, from fast hyperbolas up to one full revolution.
        var lo = -400.0, hi = 4 * .pi * .pi - 1e-3
        guard let longest = time(hi), longest > seconds else { return nil }
        for _ in 0..<200 {
            let mid = (lo + hi) / 2
            if let t = time(mid), t > seconds { hi = mid } else { lo = mid }
            if hi - lo < 1e-13 * max(1, abs(hi)) { break }
        }
        let z = (lo + hi) / 2, yz = y(z)
        guard let reached = time(z), abs(reached - seconds) < 1e-5 * seconds else { return nil }
        let f = 1 - yz / a, g = A * sqrt(yz / mu), gd = 1 - yz / b
        return ((r2 - f * r1) / g, (gd * r2 - r1) / g)
    }
}
