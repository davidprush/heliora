import Foundation
import HelioraCore
import simd

/// The bundled star catalogue and constellation figures, read once.
public enum SkyData {
    public static let stars: StarCatalog? = (try? Data(contentsOf: Resources.url("Sky/stars.bin"))).flatMap { try? StarCatalog(data: $0) }
    public static let constellations: [Constellation] = (try? String(contentsOf: Resources.url("Sky/figures.txt"), encoding: .utf8)).map(Constellation.read) ?? []

    /// The stars as the graphics chip wants them. The colour comes from the temperature; the shader works out the brightness.
    static let points: [StarData] = (stars?.stars ?? []).map { StarData(direction: SIMD4($0.direction.float, Float($0.magnitude)), color: SIMD4(blackbody($0.temperature), 0)) }

    /// Colour of a glowing body in linear sRGB: Planck's law seen through the colour matching functions of the CIE 1931 observer. The largest part is 1.
    public static func blackbody(_ kelvin: Double) -> SIMD3<Float> {
        /// A bell with a different width on each side, as in the fit by Wyman, Sloan and Shirley.
        func bell(_ x: Double, _ m: Double, _ a: Double, _ b: Double) -> Double { let t = (x - m) / (x < m ? a : b); return exp(-0.5 * t * t) }
        var c = Vec3.zero
        for nm in stride(from: 380.0, through: 780, by: 5) {
            let light = pow(nm / 560, -5) / (exp(1.438_776_9e7 / (nm * kelvin)) - 1)
            c += Vec3(1.056 * bell(nm, 599.8, 37.9, 31.0) + 0.362 * bell(nm, 442.0, 16.0, 26.7) - 0.065 * bell(nm, 501.1, 20.4, 26.2), 0.821 * bell(nm, 568.8, 46.9, 40.5) + 0.286 * bell(nm, 530.9, 16.3, 31.1), 1.217 * bell(nm, 437.0, 11.8, 36.0) + 0.681 * bell(nm, 459.0, 26.0, 13.8)) * light
        }
        let rgb = Vec3(3.2406 * c.x - 1.5372 * c.y - 0.4986 * c.z, -0.9689 * c.x + 1.8758 * c.y + 0.0415 * c.z, 0.0557 * c.x - 0.2040 * c.y + 1.0570 * c.z)
        let kept = simd_max(rgb, Vec3.zero)
        return (kept / max(kept.max(), 1e-12)).float
    }

    /// Places on the sky that never move, worked out once.
    static let deepSky: [(object: DeepSkyObject, direction: Vec3, base: DeepSkyData)] = DeepSkyObject.all.map { o in
        let d = o.direction, a = o.axes, l = o.look
        return (o, d, DeepSkyData(direction: SIMD4(d.float, Float((o.major / 120).radians)), longAxis: SIMD4(a.long.float, Float(o.minor / o.major)), shortAxis: SIMD4(a.short.float, Float(o.shape.rawValue)),
                                  look: SIMD4(Float(l.arms), Float(l.core), Float(l.lane), Float(l.cool)), more: SIMD4(Float(l.round), Float(l.hole), Float(l.extra), 1)))
    }
    static let centres: [(name: String, id: String, direction: Vec3)] = stars.map { s in constellations.map { ($0.name, $0.id, $0.centre(in: s)) } } ?? []
    static let named: [(name: String, magnitude: Double, direction: Vec3)] = (stars?.stars ?? []).compactMap { s in s.name.map { ($0, s.magnitude, s.direction) } }.sorted { $0.1 < $1.1 }
}

/// Lines on the sky that were worked out before.
struct SkyLineKey: Hashable { var kind: Int, step: Int, x: Int, y: Int, scale: Float }

extension SceneBuilder {
    /// Everything on the sky is drawn this far away in km, behind every world.
    static let skyDistance = 1e12

    /// Brightness of a deep-sky object in the picture. To the bare eye it is as faint as it really is. When it fills the view it shows what a long exposure would.
    static func strength(_ o: DeepSkyObject, field: Double) -> Double {
        let share = o.major / (field * 60), x = ((log(share) - log(0.03)) / (log(0.40) - log(0.03))).clamped(0, 1), t = x * x * (3 - 2 * x)
        let eye = (0.060 * pow(10, -0.24 * (o.surfaceBrightness - 13.3))).clamped(0.012, 0.20)
        return eye * pow(0.62 / eye, t)
    }

    /// Stars and deep-sky objects for a camera.
    func addDeepSky(to scene: inout RenderScene, size: SIMD2<Float>) {
        let field = scene.pose.fieldOfView, reach = cos(min(.pi, SceneBuilder.cornerAngle(scene.pose, aspect: Double(size.x / size.y)))), pixel = field.radians / Double(size.y)
        scene.frame.sky.y = max(1, size.y / 900)
        scene.frame.sky.z = Float((log(46 / field) / log(92)).clamped(0, 1))
        for o in SkyData.deepSky {
            let half = Double(o.base.direction.w), near = o.direction.dot(scene.pose.forward)
            guard acos(near.clamped(-1, 1)) - half * 1.5 < acos(reach), half * 2 > pixel * 1.6 else { continue }
            var d = o.base; d.more.w = Float(SceneBuilder.strength(o.object, field: field))
            scene.deepSky.append(d)
        }
    }
    /// Angle from the middle of the picture to its corner.
    static func cornerAngle(_ pose: CameraPose, aspect: Double) -> Double { atan(tan(pose.fieldOfView.radians / 2) * sqrt(1 + aspect * aspect)) }

    /// Glare of the brightest lit world in the picture, which hides faint stars and the Milky Way beside it.
    func addGlare(to scene: inout RenderScene, aspect: Double) {
        let corner = SceneBuilder.cornerAngle(scene.pose, aspect: aspect)
        for s in scene.spheres + scene.underlay + (scene.terrain.map { [$0.sphere] } ?? []) {
            let c = SIMD3(s.center.x, s.center.y, s.center.z), far = simd_length(c)
            guard far > 0 else { continue }
            let d = c / far, angle = asin(min(1, s.center.w / far)), lit = (1 - simd_dot(d, SIMD3(s.sun.x, s.sun.y, s.sun.z))) / 2, off = Double(acos(simd_clamp(simd_dot(d, scene.pose.forward.float), -1, 1)) - angle)
            let seen = Float(1 - 0.7 * ((off - corner) / 0.35).clamped(0, 1)), g = 1.7 * lit * lit * pow(min(1, angle / 0.40), 1.3) * seen
            if g > scene.frame.sky.x { scene.frame.sky.x = g; scene.frame.glare = SIMD4(d, angle) }
        }
        for s in scene.suns {
            let c = SIMD3(s.center.x, s.center.y, s.center.z), far = simd_length(c), d = c / max(far, 1), off = Double(acos(simd_clamp(simd_dot(d, scene.pose.forward.float), -1, 1)))
            let g = 1.3 * Float(min(1, pow(Astro.au / Double(far), 1.2)) * (1 - ((off - corner) / 0.25).clamped(0, 1)))
            if g > scene.frame.sky.x { scene.frame.sky.x = g; scene.frame.glare = SIMD4(d, asin(min(1, s.center.w / far))) }
        }
    }

    // MARK: Lines and names

    /// Constellations, grids and names, as the crew has chosen. They hide behind worlds like the stars do.
    func addSkyOverlays(to scene: inout RenderScene, aspect: Double, scale: Float) {
        let wanted = scene.options.sky
        guard !wanted.isEmpty, let stars = SkyData.stars else { return }
        let pose = scene.pose, field = pose.fieldOfView, corner = SceneBuilder.cornerAngle(pose, aspect: aspect)
        let covers = (scene.spheres + scene.underlay + scene.suns + (scene.terrain.map { [$0.sphere] } ?? [])).map { s -> (Vec3, Double) in let c = Vec3(Double(s.center.x), Double(s.center.y), Double(s.center.z)); return (c.normalizedOrZero, asin(min(1, Double(s.center.w) / max(c.length, 1e-9)))) }
        func isOpen(_ d: Vec3) -> Bool { !covers.contains { acos($0.0.dot(d).clamped(-1, 1)) < $0.1 } }
        func name(_ id: String, _ text: String, _ d: Vec3, offset: Double, _ style: SceneLabel.Style, deep: String? = nil) {
            guard let p = pose.project(d * SceneBuilder.skyDistance, aspect: aspect), p.x > 0, p.x < 1, p.y > 0, p.y < 1, isOpen(d) else { return }
            var l = SceneLabel(id: id, text: text, point: p, offset: offset, style: style, body: nil); l.deepSky = deep
            scene.labels.append(l)
        }
        func draw(_ lines: [SegmentInstance]) {
            let f = pose.forward.float * Float(1 / SceneBuilder.skyDistance), limit = Float(cos(min(.pi, corner + 0.12)))
            for s in lines where simd_dot(SIMD3(s.a.x, s.a.y, s.a.z), f) > limit || simd_dot(SIMD3(s.b.x, s.b.y, s.b.z), f) > limit { scene.segments.append(s) }
        }
        if wanted.equatorial { draw(grid(0, field: field, look: pose.forward, scale: scale)) }
        if wanted.ecliptic { draw(grid(1, field: field, look: pose.forward, scale: scale)) }
        if wanted.constellations {
            draw(kept(SkyLineKey(kind: 2, step: 0, x: 0, y: 0, scale: scale)) {
                SkyData.constellations.flatMap { c in c.links.compactMap { a, b -> SegmentInstance? in
                    guard let p = stars.star(hr: a)?.direction, let q = stars.star(hr: b)?.direction else { return nil }
                    // Lines stop short of the stars, so the stars stay clear.
                    let gap = min(0.32.radians / max(acos(p.dot(q).clamped(-1, 1)), 1e-6), 0.22)
                    return SceneBuilder.line(p + (q - p) * gap, q + (p - q) * gap, [0.24, 0.46, 0.85], alpha: 0.40, width: 1.35 * scale)
                } }
            })
            for c in SkyData.centres { name("con-" + c.id, c.name, c.direction, offset: 0, .constellation) }
        }
        if wanted.names {
            let faintest = field > 30 ? 1.75 : field > 12 ? 2.4 : 9
            for s in SkyData.named { if s.magnitude > faintest { break }; name("star-" + s.name, s.name, s.direction, offset: 0.009, .star) }
            for o in SkyData.deepSky {
                let o = o.object, share = o.major / (field * 60)
                guard share > 0.9 ? false : field > 30 ? o.magnitude < 4.5 : field > 10 ? o.magnitude < 7 : true else { continue }
                name("deep-" + o.id, field > 20 && !["LMC", "SMC"].contains(o.id) ? o.id : o.name, o.direction, offset: min(0.12, share * 0.5 * o.minor / o.major) + 0.008, .deepSky, deep: o.id)
            }
        }
        if wanted.equatorial { nameGrid(0, pose: pose, aspect: aspect, field: field, name: { name($0, $1, $2, offset: -0.004, .grid) }) }
        if wanted.ecliptic { nameGrid(1, pose: pose, aspect: aspect, field: field, name: { name($0, $1, $2, offset: 0.004, .ecliptic) }) }
    }

    static func line(_ a: Vec3, _ b: Vec3, _ color: SIMD3<Float>, alpha: Float, width: Float) -> SegmentInstance {
        SegmentInstance(a: SIMD4((a * skyDistance).float, alpha), b: SIMD4((b * skyDistance).float, alpha), color: SIMD4(color, width), style: .zero)
    }
    private func kept(_ key: SkyLineKey, _ make: () -> [SegmentInstance]) -> [SegmentInstance] {
        if let l = skyLines[key] { return l }
        if skyLines.count > 10 { skyLines.removeAll() }
        let l = make(); skyLines[key] = l
        return l
    }
    /// Degrees between the lines of a grid, along and across, for a field of view.
    static func gridStep(_ field: Double) -> (along: Double, across: Double) { field > 20 ? (15, 10) : field > 6 ? (5, 5) : (1, 1) }
    private static func spot(_ kind: Int, _ a: Double, _ b: Double) -> Vec3 { kind == 0 ? SkyFrame.direction(ra: a, dec: b) : SkyFrame.direction(longitude: a, latitude: b) }
    private static func place(_ kind: Int, _ d: Vec3) -> (Double, Double) { if kind == 0 { let p = SkyFrame.equatorial(d); return (p.ra, p.dec) }; let p = SkyFrame.ecliptic(d); return (p.longitude, p.latitude) }

    /// Lines of right ascension and declination (kind 0) or of ecliptic longitude and latitude (kind 1). Fine grids cover only the part in view.
    private func grid(_ kind: Int, field: Double, look: Vec3, scale: Float) -> [SegmentInstance] {
        let step = SceneBuilder.gridStep(field), (a0, b0) = SceneBuilder.place(kind, look), whole = field > 20, near = (a: (a0 / step.along).rounded() * step.along, b: (b0 / step.across).rounded() * step.across), key = SkyLineKey(kind: kind, step: Int(step.along), x: whole ? 0 : Int(near.a), y: whole ? 0 : Int(near.b), scale: scale)
        return kept(key) {
            let color: SIMD3<Float> = kind == 0 ? [0.13, 0.50, 0.52] : [0.62, 0.43, 0.14], rows = whole ? 180.0 : field * 1.4, columns = whole ? 180.0 : min(180, field * 1.8 / max(0.15, cos((abs(near.b) + field * 0.8).clamped(0, 89).radians)))
            var lines: [SegmentInstance] = []
            func add(_ p: (Double, Double), _ q: (Double, Double), main: Bool) { lines.append(SceneBuilder.line(SceneBuilder.spot(kind, p.0, p.1), SceneBuilder.spot(kind, q.0, q.1), main ? color * 1.7 : color, alpha: main ? 0.55 : 0.26, width: (main ? 1.7 : 1) * scale)) }
            let top = 90 - step.across, low = max(-top, near.b - rows), high = min(top, near.b + rows), part = whole ? 5.0 : step.along / 2
            for a in stride(from: whole ? 0 : near.a - columns, to: whole ? 359.9 : near.a + columns + 0.01, by: step.along) { for b in stride(from: whole ? -top : low, to: (whole ? top : high) - 0.01, by: part) { add((a, b), (a, min(b + part, whole ? top : high)), main: false) } }
            for b in stride(from: whole ? -top : low, through: (whole ? top : high) + 0.01, by: step.across) { for a in stride(from: whole ? 0 : near.a - columns, to: whole ? 359.9 : near.a + columns, by: part) { add((a, b), (a + part, b), main: abs(b) < 0.01) } }
            return lines
        }
    }
    /// Numbers along the lower part of the picture and beside its middle.
    private func nameGrid(_ kind: Int, pose: CameraPose, aspect: Double, field: Double, name: (String, String, Vec3) -> Void) {
        let step = SceneBuilder.gridStep(field), t = tan(field.radians / 2), low = SceneBuilder.place(kind, (pose.forward - pose.up * t * (kind == 0 ? 0.52 : 0.40)).normalizedOrZero), side = SceneBuilder.place(kind, (pose.forward + pose.right * t * aspect * (kind == 0 ? -0.40 : 0.40)).normalizedOrZero)
        if abs(low.1) < 78 {
            for a in stride(from: 0, to: 359.9, by: step.along) {
                let text: String
                if kind == 1 { text = "λ \(Int(a))°" } else { let m = Int(a * 4); text = m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
                name("grid-\(kind)-a\(Int(a))", text, SceneBuilder.spot(kind, a, low.1))
            }
        }
        for b in stride(from: -90 + step.across, through: 90 - step.across, by: step.across) { name("grid-\(kind)-b\(Int(b))", kind == 0 ? "\(b < 0 ? "−" : b > 0 ? "+" : "")\(Int(abs(b)))°" : "β \(b < 0 ? "−" : b > 0 ? "+" : "")\(Int(abs(b)))°", SceneBuilder.spot(kind, side.0, b)) }
    }

    // MARK: Telescope

    /// Only the sky, from one direction.
    public func openSky(_ pose: CameraPose, size: SIMD2<Float>, options: RenderOptions, clock: Double = 0) -> RenderScene { begin(pose, size: size, options: options, clock: clock) }

    /// What the telescope sees of a galaxy, nebula or cluster. North is up.
    public func telescope(deepSky o: DeepSkyObject, power: Telescope, size: SIMD2<Float>, options: RenderOptions, clock: Double) -> RenderScene {
        let pose = CameraPose(position: .zero, forward: o.direction, up: SkyFrame.celestialPole, fieldOfView: power.field.degrees, near: 0.002)
        var scene = begin(pose, size: size, options: options, clock: clock)
        addSkyOverlays(to: &scene, aspect: Double(size.x / size.y), scale: max(1, size.y / 900))
        return scene
    }
}

extension RenderScene {
    /// Lines on the picture: grids, constellations, orbits and paths.
    public var skyLineCount: Int { segments.count }
    /// Whether the picture draws this deep-sky object.
    public func holds(_ o: DeepSkyObject) -> Bool {
        let d = o.direction.float
        return deepSky.contains { simd_distance(SIMD3($0.direction.x, $0.direction.y, $0.direction.z), d) < 1e-6 }
    }
    /// Where the graphics chip puts a direction, in 0...1 from the top left. This is the shader's own sum in single precision.
    public func drawnPoint(_ d: Vec3) -> SIMD2<Double> {
        let p = frame.viewProjection * SIMD4(d.float, 1)
        return SIMD2(Double(p.x / p.w) * 0.5 + 0.5, 0.5 - Double(p.y / p.w) * 0.5)
    }
}
