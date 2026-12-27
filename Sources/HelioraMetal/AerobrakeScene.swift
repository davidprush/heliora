import Foundation
import HelioraCore
import simd

/// What the picture of an aerobraking arrival shows.
public struct AerobrakeView {
    public enum Seat: Int, CaseIterable, Sendable { case orbit, pass; public var title: String { self == .orbit ? "Whole orbit" : "Pass close up" } }
    public var pass: AerobrakePass
    /// Safe heights of the pass in km at this speed.
    public var corridor: ClosedRange<Double>?
    /// Orbits left behind by the two edges of the corridor, highest first.
    public var edges: [AerobrakePass] = []
    /// High point in km of the orbit to reach in the end.
    public var goal: Double
    public var seat = Seat.orbit
    /// Turn, tilt and closeness chosen by hand.
    public var yaw = 0.0, pitch = 0.0, zoom = 1.0
    public init(pass: AerobrakePass, corridor: ClosedRange<Double>?, goal: Double) { self.pass = pass; self.corridor = corridor; self.goal = goal }
}

extension SceneBuilder {
    /// A flat path under the pull of one world, from a place and a velocity in its plane.
    struct FlatConic {
        let p, e, turn: Double
        init(_ r: SIMD2<Double>, _ v: SIMD2<Double>, mu: Double) {
            let l = r.x * v.y - r.y * v.x, d = simd_length(r), k = SIMD2(v.y * l, -v.x * l) / mu - r / d
            p = l * l / mu; e = simd_length(k); turn = atan2(k.y, k.x)
        }
        /// Place at an angle from the low point.
        func place(_ nu: Double) -> SIMD2<Double> { let r = p / max(1 + e * cos(nu), 1e-9); return SIMD2(cos(nu + turn), sin(nu + turn)) * r }
        func angle(of r: SIMD2<Double>) -> Double { remainder(atan2(r.y, r.x) - turn, 2 * .pi) }
        /// Angle at which a path that leaves for good reaches a distance.
        func angle(at far: Double) -> Double { acos(((p / far - 1) / e).clamped(-1, 1)) }
        func points(_ a: Double, _ b: Double, _ n: Int) -> [SIMD2<Double>] { (0...n).map { place(a + (b - a) * Double($0) / Double(n)) } }
    }

    /// Axes of the flight: the first points to the lowest point, the second along the flight there. The plane holds the Sun, a little to the side, so the pass runs along the evening line.
    public static func aerobrakePlane(_ id: BodyID, at time: SimulationTime) -> (Vec3, Vec3) {
        let body = Catalog.body(id), sun = (-Ephemeris.state(of: id, at: time).position).normalizedOrZero, pole = body.orientation(at: time).act([0, 0, 1]), n = (pole - sun * pole.dot(sun)).normalizedOrZero, across = n.cross(sun)
        let x = sun * cos(1.05) + across * sin(1.05); return (x, n.cross(x))
    }

    /// An arrival that brakes in the air: the way in, the pass, the orbit after it, and the heights that are safe.
    public func aerobrake(_ view: AerobrakeView, at time: SimulationTime, size: SIMD2<Float>, options wanted: RenderOptions, clock: Double) -> RenderScene {
        let pass = view.pass, body = Catalog.body(pass.body), sky = EphemerisSnapshot(time: time), here = sky[pass.body].position, r = body.radius, top = r + (AtmosphereProfile.of(pass.body)?.top ?? 100)
        let (px, py) = SceneBuilder.aerobrakePlane(pass.body, at: time), n = px.cross(py)
        func world(_ p: SIMD2<Double>) -> Vec3 { px * p.x + py * p.y }
        let first = pass.samples[0], last = pass.samples.last!, mu = body.mu, isClose = view.seat == .pass
        let into = FlatConic(first.place, first.velocity, mu: mu), away = FlatConic(last.place, last.velocity, mu: mu), high = pass.outcome == .captured ? pass.high : r * 5
        let field = 26.0, aspect = Double(size.x / size.y), low = pass.samples.min { $0.height < $1.height }!, scale = max(1, size.y / 900)
        // The whole orbit fits the view, or else the stretch of air around the lowest point does.
        let reach = isClose ? sqrt(top * top - pow(r + max(pass.height, 0), 2)) * 1.12 : min(max(high, r * 3.2), r * 26) + r
        let middle = isClose ? px * (r + pass.height + (top - r - pass.height) * 0.22) : world(simd_length(last.place) > 0 && pass.outcome == .captured ? -SIMD2(cos(away.turn), sin(away.turn)) * (high - r) * 0.5 : SIMD2(0, 0))
        let distance = reach * (isClose ? 0.74 / aspect : 0.62) / tan(field.radians / 2) / (isClose ? 1 : min(aspect / 1.6, 1)) / view.zoom
        let tilt = (isClose ? 0.20 : 0.55) + view.pitch, spin = simd_quatd(angle: view.yaw, axis: n)
        let out = spin.act(isClose ? (n * cos(tilt) + px * sin(tilt)) : (n * cos(tilt) - py * sin(tilt))).normalizedOrZero
        let pose = CameraPose(position: middle + out * distance, forward: -out, up: isClose ? px : spin.act(py), fieldOfView: field, near: distance * 1e-4)
        var o = wanted; o.showOrbits = false; o.showNavigation = false; o.showBeacons = false
        var scene = begin(pose, size: size, options: o, clock: clock)
        for other in Catalog.family(of: pass.body) + [Catalog.body(.sol)] {
            add(other, center: sky[other.id].position - here - pose.position, radius: other.radius, sun: -sky[other.id].position, time: time, clock: clock, to: &scene, size: size, brightness: 1, sky: sky)
        }
        func line(_ p: [SIMD2<Double>], _ color: SIMD3<Float>, _ width: Float, dash: Float = 0, alpha: (Int) -> Float = { _ in 0.95 }) { polyline(p.map { world($0) - pose.position }, alpha: alpha, color: color, width: width, dash: dash, scale: scale, to: &scene) }
        func mark(_ id: String, _ text: String, _ p: SIMD2<Double>, _ color: SIMD3<Float>, gap: Double = 0.016, style: SceneLabel.Style = .apsis) {
            let q = world(p) - pose.position
            scene.sprites.append(SpriteInstance(position: SIMD4(q.float, 9 * scale), color: SIMD4(color, 1)))
            if let s = pose.project(q, aspect: aspect) { scene.labels.append(SceneLabel(id: id, text: text, point: s, offset: gap, style: style, body: nil)) }
        }
        func arc(_ radius: Double, _ half: Double, _ n: Int = 120) -> [SIMD2<Double>] { (0...n).map { let a = half * (2 * Double($0) / Double(n) - 1); return SIMD2(cos(a), sin(a)) * radius } }
        let ice = SIMD3<Float>(0.32, 0.86, 1.15), gold = SIMD3<Float>(1.15, 0.78, 0.28), green = SIMD3<Float>(0.25, 1.05, 0.55)

        let half = acos((r + pass.height).clamped(1, top) / top) * 1.25
        if isClose {
            line(arc(top, half), [0.35, 0.55, 0.85], 1.2, dash: 70) { _ in 0.7 }
            if let c = view.corridor {
                // The safe band: two edges with fine lines between them.
                for h in [c.lowerBound, c.upperBound] { line(arc(r + h, half * 0.82), green, 2.0) { i in 0.95 * sin(Float(i) / 120 * .pi).squareRoot() } }
                for i in 0...56 { let a = half * 0.82 * (2 * Double(i) / 56 - 1), d = SIMD2(cos(a), sin(a)); line([d * (r + c.lowerBound), d * (r + c.upperBound)], green, 1.1) { _ in 0.30 * sin(Float(i) / 56 * .pi).squareRoot() } }
                let a = -half * 0.40, h = r + c.upperBound, q = world(SIMD2(cos(a), sin(a)) * h) - pose.position
                if let s = pose.project(q, aspect: aspect) { scene.labels.append(SceneLabel(id: "band", text: "Capture band \(Int(c.lowerBound.rounded()))–\(Int(c.upperBound.rounded())) km", point: s, offset: -0.05, style: .swarm, body: nil)) }
            }
            let q = world(SIMD2(cos(half * 0.36), sin(half * 0.36)) * top) - pose.position
            if let s = pose.project(q, aspect: aspect) { scene.labels.append(SceneLabel(id: "air", text: "Top of the air · \(Int((top - r).rounded())) km", point: s, offset: -0.012, style: .grid, body: nil)) }
        } else {
            // Orbits that the edges of the corridor would leave.
            for e in view.edges where e.outcome == .captured { let k = FlatConic(e.samples.last!.place, e.samples.last!.velocity, mu: mu); line(k.points(k.angle(of: e.samples.last!.place), 2 * .pi - 0.02, 160), green, 1.1) { _ in 0.36 } }
            if pass.outcome == .captured, view.goal < pass.high - r { line((0...160).map { let a = Double($0) / 160 * 2 * .pi; return SIMD2(cos(a), sin(a)) * (r + view.goal) }, [0.55, 0.75, 1.0], 1.2, dash: 46) { _ in 0.55 } }
        }
        // In, along the pass coloured by its heat, and out.
        let start = into.angle(of: first.place), far = min(max(reach * 3.2, r * 6), r * 60)
        line(into.points(-min(into.angle(at: far), .pi), start, 160).reversed(), ice, 2.2, dash: 34) { i in 0.95 - 0.6 * Float(i) / 160 }
        let step = max(1, pass.samples.count / 260), hot = max(pass.peakHeating, 1e-6)
        var i = 0
        while i < pass.samples.count - 1 {
            let j = min(i + step, pass.samples.count - 1), a = pass.samples[i], b = pass.samples[j], h = Float(((a.heating + b.heating) / 2 / hot).clamped(0, 1))
            let color = h < 0.5 ? simd_mix(ice, SIMD3(1.5, 0.62, 0.16), SIMD3(repeating: h * 2)) : simd_mix(SIMD3(1.5, 0.62, 0.16), SIMD3(2.0, 1.75, 1.45), SIMD3(repeating: h * 2 - 1))
            polyline([world(a.place) - pose.position, world(b.place) - pose.position], alpha: { _ in 1 }, color: color, width: 2.4 + 2.2 * h, scale: scale, to: &scene)
            i = j
        }
        switch pass.outcome {
        case .captured:
            let from = away.angle(of: last.place), again = 2 * .pi - from
            line(away.points(from, again, 240), gold, 2.2)
            if !isClose { mark("Ap", "Ap \(Readout.distance(pass.high - r))", away.place(.pi), gold, style: .node) }
        case .escapes: let from = away.angle(of: last.place); line(away.points(from, max(from, min(away.angle(at: far), .pi)), 120), [1.2, 0.36, 0.30], 2.2) { i in 0.95 - 0.6 * Float(i) / 120 }
        case .falls: break
        }
        if isClose {
            let peak = pass.samples.max { $0.heating < $1.heating }!
            mark("Pe", "Pe \(String(format: "%.1f", max(low.height, 0))) km · \(String(format: "%.2f", simd_length(low.velocity))) km/s", low.place, [0.45, 1.3, 1.7], gap: 0.035)
            if simd_distance(peak.place, low.place) > reach * 0.06 { mark("heat", String(format: "Most heat %.2f MW/m²", peak.heating), peak.place, [1.9, 0.9, 0.3], gap: -0.09, style: .node) }
        } else { mark("Pe", pass.outcome == .falls ? "Comes down" : "Pe \(Int(max(low.height, 0).rounded())) km", low.place, [0.45, 1.3, 1.7], gap: 0.03) }
        addGlare(to: &scene, aspect: aspect)
        sort(&scene)
        return scene
    }
}
