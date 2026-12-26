import Foundation

/// The shape of an orbit and the motion along it right now.
public struct OrbitReadout: Sendable, Hashable {
    public var name: String, host: BodyID
    /// Kilometres. Periapsis and apoapsis are measured from the host's centre.
    public var semiMajorAxis: Double, periapsis: Double, apoapsis: Double
    public var eccentricity: Double
    /// Degrees from the plane named here.
    public var inclination: Double, plane: String
    /// Seconds. Infinite for an open orbit.
    public var period: Double
    /// Speed around the host in km/s, and distances to it and to the Sun in km.
    public var speed: Double, hostDistance: Double, sunDistance: Double

    /// A body on its way around its host. Nil for the Sun.
    public init?(_ id: BodyID, in sky: EphemerisSnapshot) {
        let b = Catalog.body(id)
        guard let host = b.parent else { return nil }
        let rel = sky[id] - sky[host]
        name = b.name; self.host = host
        semiMajorAxis = b.semiMajorAxis; eccentricity = b.eccentricity; inclination = b.inclinationDegrees
        plane = host == .sol || id == .moon || id == .iapetus ? "to the ecliptic" : "to the equator"
        periapsis = b.semiMajorAxis * (1 - b.eccentricity); apoapsis = b.semiMajorAxis * (1 + b.eccentricity)
        period = b.periodDays * Astro.day
        speed = rel.velocity.length; hostDistance = rel.position.length; sunDistance = sky[id].position.length
    }
    /// The ship on the orbit it would follow with the drive off.
    public init(ship: StateVector, around host: BodyID, in sky: EphemerisSnapshot) {
        let el = OrbitalElements(state: ship, mu: Catalog.body(host).mu)
        name = "ISV Meridian"; self.host = host
        semiMajorAxis = el.semiMajorAxis; eccentricity = el.eccentricity; inclination = el.inclination.degrees; plane = "to the ecliptic"
        periapsis = el.periapsis; apoapsis = el.apoapsis; period = el.period
        speed = ship.velocity.length; hostDistance = ship.position.length; sunDistance = (sky[host].position + ship.position).length
    }
}

/// Sunlight that comes through Saturn's rings.
public enum RingLight {
    /// Height of the Sun over the ring plane in degrees. Positive is north.
    public static func sunHeight(at time: SimulationTime) -> Double { asin((-Ephemeris.state(of: .saturn, at: time).position).normalizedOrZero.dot(Catalog.body(.saturn).pole).clamped(-1, 1)).degrees }

    /// The first time when the Sun stands this high over the rings on the north side.
    public static func time(sunHeight wanted: Double, after start: SimulationTime) -> SimulationTime {
        var best = start, least = Double.infinity
        // One Saturn year in steps of ten days.
        for i in 0..<1080 {
            let t = start + Double(i) * 10 * Astro.day, miss = abs(sunHeight(at: t) - wanted)
            if miss < least { least = miss; best = t }
            if miss < 0.2 { break }
        }
        return best
    }

    /// What the rings do to the light on its way to a point: where the ray crosses them in km, how deep the ice is along the ray, and the share that gets through.
    /// Nil when the ray misses the rings.
    public static func shade(at point: Vec3, in sky: EphemerisSnapshot) -> (radius: Double, depth: Double, light: Double)? {
        let p = point - sky[.saturn].position, sun = (-point).normalizedOrZero, pole = Catalog.body(.saturn).pole, slope = sun.dot(pole)
        guard abs(slope) > 1e-6 else { return nil }
        let t = -p.dot(pole) / slope
        guard t > 0 else { return nil }
        let r = (p + sun * t).length, depth = RingBands.saturn(at: r).depth / abs(slope)
        return RingBands.band(r) == nil ? nil : (r, depth, exp(-depth))
    }
}

/// Which shadow a place is in, and how deep.
public struct ShadowReadout: Sendable, Hashable {
    public enum State: String, Sendable, CaseIterable {
        case sunlit, penumbra, umbra, antumbra, ringShadow
        public var title: String { switch self { case .sunlit: "Sunlit"; case .penumbra: "Penumbra"; case .umbra: "Umbra"; case .antumbra: "Antumbra"; case .ringShadow: "Ring shadow" } }
    }
    public var place: String
    public var state: State
    /// Share of the Sun's light that arrives, 0 to 1.
    public var light: Double
    /// Apparent radius of the Sun, and of the body in front, in arcseconds.
    public var sunRadius: Double
    public var occluder: BodyID?, occluderRadius: Double?
    /// Angle between their centres in arcseconds.
    public var separation: Double?
    /// Length of the full shadow behind the body in front, and the widths of both shadows at this place, in km. A negative umbra is a ring-shaped eclipse.
    public var coneLength: Double?, umbraWidth: Double?, penumbraWidth: Double?
    /// The ring that shades the place, the depth of its ice along the ray and the latitude of the darkest shade.
    public var ring: String?, ringDepth: Double?, ringLatitude: Double?
    /// Covered share of the Sun's disc.
    public var covered: Double { 1 - light }

    /// Length of the cone where a sphere hides the whole Sun.
    public static func umbraLength(radius r: Double, sunDistance d: Double) -> Double { let R = Catalog.body(.sol).radius; return r >= R ? .infinity : r * d / (R - r) }

    /// At any point in space.
    public init(at point: Vec3, named place: String, in sky: EphemerisSnapshot, blockedBy known: BodyID? = nil) {
        self.place = place
        let d = max(point.length, 1), R = Catalog.body(.sol).radius
        sunRadius = asin(min(1, R / d)) / Observation.arcsecond
        var (view, by) = known.map { (SunlightView(from: point, body: sky[$0].position, radius: Catalog.body($0).radius), $0 as BodyID?) } ?? Eclipse.sunlight(at: point, in: sky)
        if view.region == .sunlit { by = nil; view = .clear }
        light = view.share
        state = switch view.region { case .sunlit: .sunlit; case .penumbra: .penumbra; case .umbra: .umbra; case .antumbra: .antumbra }
        if let id = by {
            let o = sky[id].position, r = Catalog.body(id).radius, to = o - point, along = to.dot(-point / d)
            occluder = id
            occluderRadius = asin(min(1, r / max(to.length, r))) / Observation.arcsecond
            separation = atan2(to.cross(-point).length, to.dot(-point)) / Observation.arcsecond
            coneLength = ShadowReadout.umbraLength(radius: r, sunDistance: o.length)
            umbraWidth = 2 * (r - along * (R - r) / o.length); penumbraWidth = 2 * (r + along * (R + r) / o.length)
        }
    }

    /// The darkest place on a body right now: under the axis of a shadow, or under the rings of Saturn. Nil for the Sun.
    public init?(on id: BodyID, in sky: EphemerisSnapshot) {
        guard id != .sol else { return nil }
        let body = Catalog.body(id), here = sky[id].position, sun = (-here).normalizedOrZero, name = body.name
        for o in Eclipse.occluders(on: id, in: sky) {
            let a = Eclipse.alignment(of: o.id, on: id, occluderAt: sky[o.id].position, bodyAt: here)
            guard a.isEclipse else { continue }
            let miss = o.offset - sun * o.offset.dot(sun), side = min(miss.length, body.radius), spot = miss.normalizedOrZero * side + sun * max(0, body.radius * body.radius - side * side).squareRoot()
            self.init(at: here + spot, named: "Under the shadow on \(name)", in: sky, blockedBy: o.id)
            if state != .sunlit { return }
        }
        self.init(at: here + sun * body.radius * 1.0001, named: "Noon on \(name)", in: sky, blockedBy: .sol)
        occluder = nil; state = .sunlit; light = 1
        guard id == .saturn else { return }
        // Along the noon meridian, from pole to pole.
        let q = body.orientation(at: sky.time), local = q.inverse.act(sun), noon = atan2(local.y, local.x).degrees
        var best: (latitude: Double, radius: Double, depth: Double, light: Double)?
        for i in -340...340 {
            let latitude = Double(i) / 4, d = Landmark.direction(latitude: latitude, longitude: noon), point = here + q.act(d * body.figure.radius(d))
            guard (point - here).dot(sun) > 0, let s = RingLight.shade(at: point, in: sky), s.depth > best?.depth ?? 0.02 else { continue }
            best = (latitude, s.radius, s.depth, s.light)
        }
        guard let b = best else { return }
        place = "Under the rings on Saturn"
        state = .ringShadow; light = b.light; ring = RingBands.band(b.radius)?.name; ringDepth = b.depth; ringLatitude = b.latitude
    }

    /// The ship, with the shade of Saturn's rings.
    public init(ship: Vec3, near host: BodyID, in sky: EphemerisSnapshot) {
        self.init(at: ship, named: "At the ship", in: sky)
        let family = Catalog.family(of: host).first?.id
        guard state == .sunlit, family == .saturn, let s = RingLight.shade(at: ship, in: sky), s.depth > 0.02 else { return }
        state = .ringShadow; light = s.light; ring = RingBands.band(s.radius)?.name; ringDepth = s.depth
    }
}

/// How large things are in the picture.
public struct ScaleReadout: Sendable, Hashable {
    /// Length of the bar in km, and its width in points.
    public var length: Double, width: Double
    /// Field of view and apparent width of the subject, in arcseconds.
    public var field: Double, subjectWidth: Double

    /// Kilometres across the picture's height at a distance.
    public static func span(distance: Double, fieldOfView: Double) -> Double { 2 * distance * tan(fieldOfView.radians / 2) }
    /// The longest bar of 1, 2 or 5 times a power of ten that fits. Bars from a tenth of an AU up are round numbers of AU.
    public static func bar(perPoint k: Double, maximum: Double) -> (length: Double, width: Double) {
        guard k > 0, k.isFinite, maximum > 0 else { return (0, 0) }
        let unit = k * maximum >= 0.1 * Astro.au ? Astro.au : 1, room = k * maximum / unit, base = pow(10, floor(log10(room))), step = [5.0, 2, 1].first { $0 * base <= room * (1 + 1e-12) } ?? 1
        return (step * base * unit, step * base * unit / k)
    }
    public init(distance: Double, radius: Double, fieldOfView: Double, height: Double, maximum: Double = 210) {
        (length, width) = ScaleReadout.bar(perPoint: ScaleReadout.span(distance: distance, fieldOfView: fieldOfView) / max(height, 1), maximum: maximum)
        field = fieldOfView * 3600; subjectWidth = Observation.angularDiameter(radius: radius, range: distance)
    }
    public var label: String { ScaleReadout.label(length) }
    public var lightLabel: String { "light \(Readout.lightTime(length / Observation.speedOfLight))" }
    public static func label(_ km: Double) -> String {
        if km >= 0.1 * Astro.au { return String(format: "%g AU", (km / Astro.au * 1000).rounded() / 1000) }
        if km >= 1e6 { return String(format: "%g million km", km / 1e6) }
        return km >= 1 ? Readout.grouped(km) + " km" : String(format: "%g m", km * 1000)
    }
}

/// Io, Europa and Ganymede, whose laps stay in step.
public enum LaplaceResonance {
    public static let moons: [BodyID] = [.io, .europa, .ganymede]
    /// Laps that each moon makes while Ganymede makes one.
    public static let laps: [Double] = moons.map { Catalog.body(.ganymede).periodDays / Catalog.body($0).periodDays }
    /// How far the three rates are from a perfect lock, in degrees a day. The real moons hold it at zero.
    public static var drift: Double { let n = moons.map { 360 / Catalog.body($0).periodDays }; return n[0] - 3 * n[1] + 2 * n[2] }
    /// Direction of each moon from Jupiter in the plane of its equator, in radians.
    public static func angles(in sky: EphemerisSnapshot) -> [Double] {
        let pole = Catalog.body(.jupiter).pole, x = pole.anyPerpendicular, y = pole.cross(x)
        return moons.map { let p = sky[$0].position - sky[.jupiter].position; return atan2(p.dot(y), p.dot(x)) }
    }
}
