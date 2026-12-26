import Foundation

/// How much of the Sun can be seen from a point in space, and which part of a shadow the point is in.
public struct SunlightView: Sendable, Hashable {
    public enum Region: String, Sendable { case sunlit, penumbra, umbra, antumbra }
    /// Visible share of the Sun's disc, 0 to 1.
    public var share: Double
    public var region: Region
    public static let clear = SunlightView(share: 1, region: .sunlit)

    /// The Sun and one sphere as two discs in the sky. The shader for surfaces uses the same formula.
    public init(from point: Vec3, sun: Vec3 = .zero, sunRadius: Double = Catalog.body(.sol).radius, body: Vec3, radius: Double) {
        let s = sun - point, b = body - point, ds = s.length, db = b.length
        guard db < ds, db > 0 else { self = .clear; return }
        let a = asin(min(1, sunRadius / ds)), c = asin(min(1, radius / db)), gap = atan2(s.cross(b).length, s.dot(b))
        let covered = SunlightView.overlap(sun: a, disc: c, gap: gap)
        share = max(0, 1 - covered)
        region = gap >= a + c ? .sunlit : gap <= c - a ? .umbra : gap <= a - c ? .antumbra : .penumbra
        if region == .umbra { share = 0 }
    }
    private init(share: Double, region: Region) { self.share = share; self.region = region }

    /// Share of the first disc that the second one hides.
    public static func overlap(sun a: Double, disc c: Double, gap d: Double) -> Double {
        if d >= a + c { return 0 }
        if d <= c - a { return 1 }
        if d <= a - c { return (c / a) * (c / a) }
        let x = ((d * d + a * a - c * c) / (2 * d * a)).clamped(-1, 1), y = ((d * d + c * c - a * a) / (2 * d * c)).clamped(-1, 1)
        let lens = a * a * acos(x) + c * c * acos(y) - 0.5 * max(0, (-d + a + c) * (d + a - c) * (d - a + c) * (d + a + c)).squareRoot()
        return (lens / (.pi * a * a)).clamped(0, 1)
    }
}

/// Bodies in each other's shadow.
public enum Eclipse {
    public struct Occluder: Sendable { public var id: BodyID; /// Centre relative to the shadowed body, in km.
        public var offset: Vec3; public var radius: Double }

    /// Neighbours whose shadow or half-shadow touches a body now, or its rings. Largest first.
    public static func occluders(on id: BodyID, in sky: EphemerisSnapshot, limit: Int = 4) -> [Occluder] {
        let body = Catalog.body(id), here = sky[id].position, d = here.length
        guard id != .sol, d > 0 else { return [] }
        let toSun = -here / d, sunRadius = Catalog.body(.sol).radius, reach = body.radius * (body.ring.map { $0.kind == .dust ? 1.05 : $0.outer } ?? 1.05)
        var found: [Occluder] = []
        for other in Catalog.family(of: id) where other.id != id && other.id != .sol {
            let offset = sky[other.id].position - here, along = offset.dot(toSun)
            guard along > 0 else { continue }
            let miss = (offset - toSun * along).length
            if miss < reach + other.radius + along * (sunRadius + other.radius) / d { found.append(Occluder(id: other.id, offset: offset, radius: other.radius)) }
        }
        return Array(found.sorted { $0.radius > $1.radius }.prefix(limit))
    }

    /// Sunlight that reaches a point in space, and the body in the way if there is one.
    public static func sunlight(at point: Vec3, in sky: EphemerisSnapshot) -> (view: SunlightView, by: BodyID?) { sunlight(at: point, states: sky.states) }
    static func sunlight(at point: Vec3, states: [StateVector]) -> (view: SunlightView, by: BodyID?) {
        let d = point.length
        guard d > 0 else { return (.clear, nil) }
        let toSun = -point / d, sunRadius = Catalog.body(.sol).radius
        var worst = (view: SunlightView.clear, by: BodyID?.none)
        for (i, body) in Catalog.pulls.enumerated() where Catalog.hosts[i] >= 0 {
            let offset = states[i].position - point, along = offset.dot(toSun)
            guard along > 0, along < d, (offset - toSun * along).length < body.radius * 1.01 + along * (sunRadius + body.radius) * 1.05 / max(d - along, 1) else { continue }
            let v = SunlightView(from: point, body: states[i].position, radius: body.radius)
            if v.share < worst.view.share { worst = (v, Catalog.bodies[i].id) }
        }
        return worst
    }

    /// The shadow of one body on another at one moment, in km on the plane through the shadowed body's centre.
    public struct Alignment: Sendable {
        /// Distance of the shadow's axis from the centre, and the radii of the full and the half shadow there.
        /// A negative umbra means that the tip of the cone falls short, which makes a ring eclipse.
        public var miss: Double, umbra: Double, penumbra: Double
        /// True when the occluder is on the sunward side.
        public var isSunward: Bool
        public var radius: Double

        public var isEclipse: Bool { isSunward && miss < radius + penumbra }
        /// The deepest kind of shadow anywhere on the body.
        public var region: SunlightView.Region { !isEclipse ? .sunlit : miss < radius + abs(umbra) ? (umbra > 0 ? .umbra : .antumbra) : .penumbra }
        /// The whole body is inside the full shadow.
        public var isTotal: Bool { umbra > 0 && miss + radius <= umbra }
    }
    public static func alignment(of occluder: BodyID, on id: BodyID, occluderAt o: Vec3, bodyAt b: Vec3) -> Alignment {
        let d = b.length, toSun = -b / d, offset = o - b, along = offset.dot(toSun), miss = (offset - toSun * along).length
        let R = Catalog.body(.sol).radius, r = Catalog.body(occluder).radius, reach = max(o.length, 1)
        return Alignment(miss: miss, umbra: r - along * (R - r) / reach, penumbra: r + along * (R + r) / reach, isSunward: along > 0, radius: Catalog.body(id).radius)
    }
}
