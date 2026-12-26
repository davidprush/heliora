import Foundation
import simd

/// How a body's equatorial bulge slowly turns an orbit, by first-order theory: the plane around the pole, and the ellipse within its plane.
public struct OrbitDrift: Hashable, Sendable {
    public var body: BodyID
    /// Classical elements against the body's own equator. The semi-major axis is the mean one, without the ripple of the bulge.
    public var elements: OrbitalElements
    /// Turn of the ascending node and of the periapsis, and the bulge's change to the mean motion, in radians per second.
    public var node, apsis, mean: Double
    /// Degrees per day.
    public var nodePerDay: Double { node.degrees * Astro.day }
    public var apsisPerDay: Double { apsis.degrees * Astro.day }
    /// The inclination at which the periapsis stands still, in degrees.
    public static let criticalInclination = asin((4.0 / 5).squareRoot()).degrees

    /// Nil for open orbits and for bodies that are taken as round.
    public init?(_ s: StateVector, around id: BodyID) {
        let b = Catalog.body(id)
        guard let f = Oblateness.of(id) else { return nil }
        var el = OrbitDrift.equatorial(s, around: b)
        guard el.isBound, el.periapsis > b.radius * 0.5 else { return nil }
        // Energy with the bulge stays constant along the orbit, so it gives a size that does not swing within each turn.
        let energy = s.velocity.lengthSquared / 2 - b.mu / s.position.length + Oblateness.potential(f, at: s.position)
        var a = el.semiMajorAxis
        for _ in 0..<4 { a = -b.mu / (2 * (energy - OrbitDrift.meanPotential(f, a: a, e: el.eccentricity, i: el.inclination))) }
        guard a.isFinite, a > 0 else { return nil }
        el.semiMajorAxis = a
        body = id; elements = el
        (node, apsis, mean) = OrbitDrift.rates(f, mu: b.mu, a: a, e: el.eccentricity, i: el.inclination)
    }

    static func meanPotential(_ f: Oblateness.Figure, a: Double, e: Double, i: Double) -> Double {
        -f.strength / (3 * a * a * a * pow(1 - e * e, 1.5)) * (1 - 1.5 * sin(i) * sin(i))
    }
    /// Radians per second for an orbit given by its mean size, shape and tilt against the equator.
    static func rates(_ f: Oblateness.Figure, mu: Double, a: Double, e: Double, i: Double) -> (node: Double, apsis: Double, mean: Double) {
        let p = a * (1 - e * e), k = f.strength / mu / (p * p) * (mu / (a * a * a)).squareRoot(), s2 = sin(i) * sin(i)
        return (-k * cos(i), k * (2 - 2.5 * s2), k * (1 - e * e).squareRoot() * (1 - 1.5 * s2))
    }
    /// Degrees per day of the node and the periapsis.
    public static func perDay(around id: BodyID, a: Double, e: Double, inclination: Double) -> (node: Double, apsis: Double)? {
        Oblateness.of(id).map { let r = rates($0, mu: Catalog.body(id).mu, a: a, e: e, i: inclination.radians); return (r.node.degrees * Astro.day, r.apsis.degrees * Astro.day) }
    }

    /// Elements against the equator of a body, with the node measured from the frame's x axis.
    public static func equatorial(_ s: StateVector, around b: Body) -> OrbitalElements {
        let q = b.equatorFrame.transpose
        return OrbitalElements(state: StateVector(position: q * s.position, velocity: q * s.velocity), mu: b.mu)
    }
    /// The state on an orbit given against the equator, in ecliptic axes. The mean size is kept exactly, so the speed holds a little of the bulge's share.
    public static func state(_ el: OrbitalElements, around b: Body) -> StateVector {
        let q = b.equatorFrame
        var s = el.state
        s = StateVector(position: q * s.position, velocity: q * s.velocity)
        guard let f = Oblateness.of(b.id) else { return s }
        let energy = -b.mu / (2 * el.semiMajorAxis) + meanPotential(f, a: el.semiMajorAxis, e: el.eccentricity, i: el.inclination)
        s.velocity = s.velocity.normalizedOrZero * (2 * (energy + b.mu / s.position.length - Oblateness.potential(f, at: s.position))).squareRoot()
        return s
    }

    /// A state carried along its slowly turning orbit. It leaves out the ripple within each turn, so it suits long looks ahead.
    public func carry(_ s: StateVector, seconds t: Double) -> StateVector { path(from: s)(t) }
    /// The same as a function of the seconds from now, for many points of one path.
    public func path(from s: StateVector) -> (Double) -> StateVector {
        let b = Catalog.body(body), q = b.equatorFrame, el = OrbitDrift.equatorial(s, around: b), start = el.meanAnomaly, e = el.eccentricity
        let rate = (b.mu / pow(elements.semiMajorAxis, 3)).squareRoot() + mean, node = node, apsis = apsis
        return { t in
            var el = el
            let E = Kepler.eccentricAnomaly(mean: start + (rate * t).truncatingRemainder(dividingBy: 2 * .pi), eccentricity: e)
            el.trueAnomaly = 2 * atan2((1 + e).squareRoot() * sin(E / 2), (1 - e).squareRoot() * cos(E / 2))
            el.ascendingNode += node * t; el.argumentOfPeriapsis += apsis * t
            let out = el.state
            return StateVector(position: q * out.position, velocity: q * out.velocity)
        }
    }
}

/// Orbits that use the bulge on purpose.
public enum DriftOrbit {
    /// How fast the Sun moves along the sky of a planet, in degrees per day.
    public static func sunRate(_ id: BodyID) -> Double {
        let b = Catalog.body(id)
        if let host = b.parent, host != .sol { return sunRate(host) }
        if case .planet(let p) = b.orbit { return p.LDot / Astro.julianCentury }
        return b.periodDays > 0 ? 360 / b.periodDays : 0
    }
    /// The inclination whose plane keeps up with the Sun, in degrees. Nil when no tilt is enough.
    public static func sunSynchronousInclination(around id: BodyID, a: Double, e: Double = 0) -> Double? {
        guard let flat = OrbitDrift.perDay(around: id, a: a, e: e, inclination: 0) else { return nil }
        let c = sunRate(id) / flat.node
        return abs(c) <= 1 ? acos(c).degrees : nil
    }
    /// Direction of the Sun in the plane of a body's equator, as an angle from the frame's x axis in radians.
    static func sunAngle(_ id: BodyID, at t: SimulationTime) -> Double {
        let s = Catalog.body(id).equatorFrame.transpose * -Ephemeris.state(of: id, at: t).position
        return atan2(s.y, s.x)
    }
    /// Local solar time at the ascending node in hours. A sun-synchronous orbit keeps it.
    public static func solarTime(node: Double, around id: BodyID, at t: SimulationTime) -> Double {
        let h = ((node - sunAngle(id, at: t)).degrees / 15 + 12).truncatingRemainder(dividingBy: 24)
        return h < 0 ? h + 24 : h
    }

    /// A round orbit that crosses the equator northward at the same solar time every day.
    public static func sunSynchronous(around id: BodyID, altitude: Double, solarTime hours: Double, at t: SimulationTime, anomaly: Double = 0) -> StateVector? {
        let b = Catalog.body(id), a = b.radius + altitude, e = 0.001
        guard let i = sunSynchronousInclination(around: id, a: a, e: e) else { return nil }
        let el = OrbitalElements(semiMajorAxis: a, eccentricity: e, inclination: i.radians, ascendingNode: (sunAngle(id, at: t) + ((hours - 12) * 15).radians).wrappedAngle, argumentOfPeriapsis: .pi / 2, trueAnomaly: anomaly.radians, mu: b.mu)
        return OrbitDrift.state(el, around: b)
    }
    /// A long orbit of half a turn of the Earth that lingers over the far north. The high point stands over a longitude, and half a day later over the opposite one.
    public static func molniya(over longitude: Double, at t: SimulationTime, eccentricity e: Double = 0.74, inclination: Double = OrbitDrift.criticalInclination) -> StateVector {
        let b = Catalog.body(.earth), period = b.dayLength / 2, a = cbrt(b.mu * pow(period / (2 * .pi), 2)), later = period * 0.3, mean = .pi - 0.6 * .pi
        let E = Kepler.eccentricAnomaly(mean: mean, eccentricity: e), nu = 2 * atan2((1 + e).squareRoot() * sin(E / 2), (1 - e).squareRoot() * cos(E / 2))
        // The apogee lies a quarter turn past the node, where the ground has to stand at that time.
        let q = b.equatorFrame.transpose, ground = q * b.orientation(at: t + later).act(Vec3(cos(longitude.radians), sin(longitude.radians), 0)), node = atan2(ground.y, ground.x) - .pi / 2
        return OrbitDrift.state(OrbitalElements(semiMajorAxis: a, eccentricity: e, inclination: inclination.radians, ascendingNode: node.wrappedAngle, argumentOfPeriapsis: 1.5 * .pi, trueAnomaly: nu, mu: b.mu), around: b)
    }
    /// A round orbit almost in the plane of the planet's own path, so every turn runs through its shadow.
    public static func throughShadow(around id: BodyID, radius r: Double, tilt: Double, at t: SimulationTime) -> StateVector {
        let sun = (-Ephemeris.state(of: id, at: t).position).normalizedOrZero, side = Vec3(0, 0, 1).cross(sun).normalizedOrZero, axis = Vec3(0, 0, 1) * cos(tilt.radians) + side * sin(tilt.radians)
        // It starts over the morning side.
        let out = axis.cross(sun).normalizedOrZero * -1
        return StateVector(position: out * r, velocity: axis.cross(out).normalizedOrZero * (Catalog.body(id).mu / r).squareRoot())
    }
    /// Share of each turn that an orbit spends north of a latitude.
    public static func dwell(_ s: StateVector, around id: BodyID, north latitude: Double, samples: Int = 720) -> Double {
        let b = Catalog.body(id), el = OrbitalElements(state: s, mu: b.mu), limit = sin(latitude.radians)
        guard el.isBound else { return 0 }
        let n = (0..<samples).filter { Kepler.propagate(s, mu: b.mu, seconds: el.period * Double($0) / Double(samples)).position.normalizedOrZero.dot(b.pole) > limit }.count
        return Double(n) / Double(samples)
    }
}

/// The small forces on one craft right now, for the instruments.
public struct PerturbationReadout: Hashable, Sendable {
    public var body: BodyID
    /// km/s². What the bulge and the light give here, whether or not they are switched on.
    public var bulge, light: Double
    public var bulgeDirection, lightDirection: Vec3
    /// Pull of the body itself in km/s².
    public var gravity: Double
    /// Sunlight that arrives, in W/m², the visible share of the Sun and the shadow the craft is in.
    public var flux, share: Double
    public var region: SunlightView.Region
    public var shadedBy: BodyID?
    /// Slow turns of the orbit. Nil on open orbits and around round bodies.
    public var drift: OrbitDrift?
    /// Local solar time at the ascending node in hours.
    public var nodeTime: Double?
    public var sunRate: Double

    public init(_ s: StateVector, around id: BodyID, craft: CraftSurface, in sky: EphemerisSnapshot) {
        let here = sky[id].position + s.position, seen = Eclipse.sunlight(at: here, in: sky), i = Catalog.position(of: id)
        let field = ForceField(Perturbations(oblateness: true), craft)!, a = field.bulges(at: s.position, bodies: sky.states, reference: i), p = SunPressure.acceleration(at: here, on: craft) * seen.view.share
        body = id
        bulge = a.length; bulgeDirection = a.normalizedOrZero; light = p.length; lightDirection = here.normalizedOrZero
        gravity = Catalog.body(id).mu / s.position.lengthSquared
        share = seen.view.share; region = seen.view.region; shadedBy = seen.view.region == .sunlit ? nil : seen.by
        flux = SunPressure.flux(here.length) * share
        drift = id == .sol ? nil : OrbitDrift(s, around: id)
        nodeTime = id == .sol ? nil : drift.map { DriftOrbit.solarTime(node: $0.elements.ascendingNode, around: id, at: sky.time) }
        sunRate = id == .sol ? 0 : DriftOrbit.sunRate(id)
    }
}

extension SunlightView.Region {
    public var title: String { switch self { case .sunlit: "Sunlit"; case .penumbra: "Penumbra"; case .umbra: "Umbra"; case .antumbra: "Antumbra" } }
}

extension Readout {
    /// A small acceleration given in km/s².
    public static func push(_ a: Double) -> String {
        let mm = a * 1e6
        if mm == 0 { return "0" }
        if abs(mm) >= 0.1 { return String(format: abs(mm) >= 10 ? "%.1f mm/s²" : "%.3f mm/s²", mm) }
        if abs(mm) >= 1e-4 { return String(format: abs(mm) >= 0.01 ? "%.1f µm/s²" : "%.2f µm/s²", mm * 1e3) }
        return String(format: "%.2f nm/s²", mm * 1e6)
    }
    /// A slow turn in degrees per day.
    public static func turnRate(_ d: Double) -> String { String(format: abs(d) >= 100 ? "%+.1f°/day" : "%+.4f°/day", abs(d) < 5e-5 ? 0 : d) }
    /// Hours as a clock.
    public static func clock(_ hours: Double) -> String { let m = Int((hours * 60).rounded()) % 1440; return String(format: "%02d:%02d", m / 60, m % 60) }
}
