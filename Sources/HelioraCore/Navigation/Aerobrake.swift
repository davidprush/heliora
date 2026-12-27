import Foundation
import simd

/// Arrivals at a world with air, worked out all at once: every height of the pass against every arrival speed.
/// The air is taken to stand still, and lift is taken to cancel out as the ship rolls from side to side.
public struct AerobrakeRequest: Hashable, Sendable {
    public var body: BodyID
    /// Heights of the pass in km as they would be without air, and speeds far from the world in km/s.
    public var heights: [Double], speeds: [Double]
    /// Mass on every square metre of drag area in kg/m².
    public var loading: Double

    public static let columns = 128, rows = 96
    /// Worlds with ground under air thick enough to brake in.
    public static let worlds: [BodyID] = [.mars, .earth, .venus, .titan]

    public init(_ id: BodyID, loading: Double, columns: Int = AerobrakeRequest.columns, rows: Int = AerobrakeRequest.rows) {
        let (h, s) = AerobrakeRequest.span(id)
        func spread(_ r: ClosedRange<Double>, _ n: Int) -> [Double] { (0..<n).map { r.lowerBound + (r.upperBound - r.lowerBound) * Double($0) / Double(max(n - 1, 1)) } }
        body = id; self.loading = loading; heights = spread(h, columns); speeds = spread(s, rows)
    }
    /// Heights and speeds worth looking at.
    static func span(_ id: BodyID) -> (ClosedRange<Double>, ClosedRange<Double>) {
        switch id { case .earth: (55...115, 0.5...6); case .venus: (125...215, 0.5...6); case .titan: (140...300, 0.3...6); default: (20...95, 0.5...8) }
    }
    public var evaluations: Int { heights.count * speeds.count }

    /// Pull, radius, density at the ground, scale height, top of the air, one over the loading, and the heating constant with the size of the nose in it. Lengths are in km.
    public var numbers: [Float] {
        let b = Catalog.body(body), a = AtmosphereProfile.of(body)!
        return [Float(b.mu), Float(b.radius), Float(a.density), Float(a.scaleHeight), Float(a.top), Float(1 / loading), Float(a.heating / Aerodynamics.noseRadius.squareRoot()), 0]
    }
}

/// How an arrival ends.
public enum AerobrakeOutcome: Int, Sendable, CaseIterable {
    /// Through the air and away again, into an orbit, or down to the ground.
    case escapes, captured, falls
    public var title: String { switch self { case .escapes: "Flies past"; case .captured: "Captured"; case .falls: "Comes down" } }
}

public struct AerobrakeResult: Sendable {
    public var request: AerobrakeRequest
    /// High point of the orbit after the pass in km over the ground (-1 without one, 0 for a fall), then the peaks of the air load in kPa, the heating in MW/m² and the braking in g. Row after row of speeds.
    public var cells: [SIMD4<Float>]
    public var milliseconds: Double
    public var solver: String, usesGPU: Bool
    public init(request: AerobrakeRequest, cells: [SIMD4<Float>], milliseconds: Double, solver: String, usesGPU: Bool) { self.request = request; self.cells = cells; self.milliseconds = milliseconds; self.solver = solver; self.usesGPU = usesGPU }

    public func cell(_ column: Int, _ row: Int) -> SIMD4<Float> { cells[row * request.heights.count + column] }
    public static func outcome(_ c: SIMD4<Float>) -> AerobrakeOutcome { c.x < 0 ? .escapes : c.x > 0 ? .captured : .falls }
    /// Within what the hull and the heat shield take.
    public static func isGentle(_ c: SIMD4<Float>) -> Bool { Double(c.y) < Aerodynamics.pressureLimit && Double(c.z) < Aerodynamics.heatLimit }
    /// The corridor at one speed: heights that end in an orbit and stay within the limits.
    public func corridor(row: Int) -> ClosedRange<Double>? {
        let k = request.heights.indices.filter { let c = cell($0, row); return AerobrakeResult.outcome(c) == .captured && AerobrakeResult.isGentle(c) }
        return k.isEmpty ? nil : request.heights[k.first!]...request.heights[k.last!]
    }
    /// Nearest row to a speed.
    public func row(speed: Double) -> Int { request.speeds.indices.min { abs(request.speeds[$0] - speed) < abs(request.speeds[$1] - speed) } ?? 0 }
    /// A pass in the middle of the corridor.
    public func middle(row: Int) -> Double? { corridor(row: row).map { ($0.lowerBound + $0.upperBound) / 2 } }
}

public protocol AerobrakeSolver: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    func solve(_ request: AerobrakeRequest) throws -> AerobrakeResult
}

/// The rules in single precision. AerobrakeKernel in HelioraMLX holds the same ones for the graphics chip.
enum AerobrakeRules {
    static let steps = 360, most = 1080

    static func pass(_ height: Float, _ excess: Float, _ n: [Float]) -> SIMD4<Float> {
        let mu = n[0], R = n[1], rho = n[2], H = n[3], top = R + n[4], load = n[5], hot = n[6]
        let low = R + height, turn = low * (excess * excess + 2 * mu / low).squareRoot(), across = turn / top, fast = excess * excess + 2 * mu / top
        var p = SIMD2<Float>(top, 0), v = SIMD2<Float>(-max(fast - across * across, 0).squareRoot(), across), q: Float = 0, heat: Float = 0, pull: Float = 0
        let ds = 2 * (top * top - low * low).squareRoot() / Float(steps)
        // Pull of the world and drag of the air in km/s², with the drag alone beside it.
        func push(_ p: SIMD2<Float>, _ v: SIMD2<Float>) -> SIMD2<Float> {
            let r2 = simd_length_squared(p), r = r2.squareRoot(), thick = rho * exp(-(r - R) / H), s = simd_length(v)
            return p * (-mu / (r2 * r)) - v * (500 * thick * s * load)
        }
        for _ in 0..<most {
            let s = simd_length(v), dt = ds / s, a = push(p, v), vm = v + a * (dt * 0.5), pm = p + v * (dt * 0.5), b = push(pm, vm)
            p += vm * dt; v += b * dt
            let r = simd_length(p), h = r - R
            if h <= 0 { return SIMD4(0, q, heat, pull) }
            let thick = rho * exp(-h / H), w = simd_length_squared(v)
            q = max(q, 500 * thick * w); heat = max(heat, hot * thick.squareRoot() * w * w.squareRoot() * 1000); pull = max(pull, 500 * thick * w * load * 101.971_62)
            if r >= top, simd_dot(p, v) > 0 {
                let e = w * 0.5 - mu / r
                if e >= 0 { return SIMD4(-1, q, heat, pull) }
                let a = -mu / (2 * e), l = p.x * v.y - p.y * v.x, k = max(1 - l * l / (mu * a), 0).squareRoot()
                return SIMD4(max(a * (1 + k) - R, 0.001), q, heat, pull)
            }
        }
        return SIMD4(0, q, heat, pull)
    }
}

/// Plain Swift solver over four cores.
public final class CPUAerobrakeSolver: AerobrakeSolver {
    public let name = "Swift CPU", usesGPU = false
    public init() {}
    public func solve(_ r: AerobrakeRequest) -> AerobrakeResult {
        let began = DispatchTime.now().uptimeNanoseconds, n = r.heights.count, numbers = r.numbers, heights = r.heights.map { Float($0) }, speeds = r.speeds.map { Float($0) }
        var cells = [SIMD4<Float>](repeating: .zero, count: n * speeds.count)
        cells.withUnsafeMutableBufferPointer { p in
            nonisolated(unsafe) let out = p
            DispatchQueue.concurrentPerform(iterations: speeds.count) { j in for i in 0..<n { out[j * n + i] = AerobrakeRules.pass(heights[i], speeds[j], numbers) } }
        }
        return AerobrakeResult(request: r, cells: cells, milliseconds: Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6, solver: name, usesGPU: false)
    }
}

/// One arrival in double precision, point by point, to draw it and to read its numbers.
public struct AerobrakePass: Sendable {
    public struct Sample: Sendable {
        /// Place and speed in the plane of the flight: x points to where the lowest point would be without air, y along the flight there. Kilometres and seconds from the top of the air.
        public var time: Double, place: SIMD2<Double>, velocity: SIMD2<Double>, height: Double
        public var pressure: Double, heating: Double, braking: Double
    }
    public let body: BodyID, height: Double, excess: Double
    public var outcome: AerobrakeOutcome
    /// Inside the air.
    public var samples: [Sample]
    /// Radii in km of the orbit it leaves behind. Zero without one.
    public var low = 0.0, high = 0.0
    public var peakPressure = 0.0, peakHeating = 0.0, peakBraking = 0.0
    /// Speed taken by the air in km/s, and seconds spent in it.
    public var saved = 0.0, seconds = 0.0
    /// Lowest height that is really reached.
    public var lowest = 0.0

    public init(_ id: BodyID, height: Double, excess: Double, loading: Double) {
        let b = Catalog.body(id), air = AtmosphereProfile.of(id)!, top = b.radius + air.top, low = b.radius + height, turn = low * sqrt(excess * excess + 2 * b.mu / low), across = turn / top, fast = excess * excess + 2 * b.mu / top
        // Turned so that the lowest point without air lies on the x axis.
        let e = 1 + low * excess * excess / b.mu, at = -acos(((low * (1 + e) / top - 1) / e).clamped(-1, 1)), out = SIMD2(cos(at), sin(at)), side = SIMD2(-sin(at), cos(at))
        self.init(id, place: out * top, velocity: side * across - out * sqrt(max(fast - across * across, 0)), step: 2 * sqrt(top * top - low * low) / 900, most: 4000, loading: loading, height: height, excess: excess)
    }
    /// The next pass of an orbit that already dips into the air.
    public init(_ id: BodyID, low: Double, high: Double, loading: Double) {
        let b = Catalog.body(id), top = b.radius + AtmosphereProfile.of(id)!.top, a = (low + high) / 2, e = (high - low) / (high + low), speed = sqrt(b.mu * (2 / top - 1 / a)), across = sqrt(b.mu * a * (1 - e * e)) / top
        let at = -acos(((a * (1 - e * e) / top - 1) / max(e, 1e-9)).clamped(-1, 1)), out = SIMD2(cos(at), sin(at)), side = SIMD2(-sin(at), cos(at))
        self.init(id, place: out * top, velocity: side * across - out * sqrt(max(speed * speed - across * across, 0)), step: 2 * sqrt(max(top * top - low * low, 1)) / 900, most: 4000, loading: loading, height: low - b.radius, excess: 0)
    }
    private init(_ id: BodyID, place: SIMD2<Double>, velocity: SIMD2<Double>, step ds: Double, most: Int, loading: Double, height: Double, excess: Double) {
        let b = Catalog.body(id), air = AtmosphereProfile.of(id)!
        func push(_ p: SIMD2<Double>, _ v: SIMD2<Double>) -> SIMD2<Double> {
            let r = simd_length(p); return p * (-b.mu / (r * r * r)) - v * (500 * air.density * exp(-(r - b.radius) / air.scaleHeight) * simd_length(v) / loading)
        }
        func sample(_ t: Double, _ p: SIMD2<Double>, _ v: SIMD2<Double>) -> Sample {
            let h = simd_length(p) - b.radius, s = simd_length(v), thick = air.density * exp(-h / air.scaleHeight), q = 500 * thick * s * s
            return Sample(time: t, place: p, velocity: v, height: h, pressure: q, heating: Aerodynamics.heating(density: thick, speed: s * 1000, constant: air.heating), braking: q / loading * 101.971_62)
        }
        body = id; self.height = height; self.excess = excess
        var p = place, v = velocity, t = 0.0, list = [sample(0, place, velocity)], end = AerobrakeOutcome.falls
        for _ in 0..<most {
            let dt = ds / simd_length(v), a = push(p, v), c = push(p + v * (dt / 2), v + a * (dt / 2))
            p += (v + a * (dt / 2)) * dt; v += c * dt; t += dt
            let s = sample(t, p, v); list.append(s)
            if s.height <= 0 { break }
            if s.height >= air.top, simd_dot(p, v) > 0 { end = .escapes; break }
        }
        let last = list.last!, r = simd_length(last.place), energy = simd_length_squared(last.velocity) / 2 - b.mu / r
        if end == .escapes, energy < 0 {
            end = .captured
            let a = -b.mu / (2 * energy), l = last.place.x * last.velocity.y - last.place.y * last.velocity.x, e = sqrt(max(1 - l * l / (b.mu * a), 0))
            low = a * (1 - e); high = a * (1 + e)
        }
        outcome = end; samples = list; seconds = t
        peakPressure = list.map(\.pressure).max()!; peakHeating = list.map(\.heating).max()!; peakBraking = list.map(\.braking).max()!; lowest = list.map(\.height).min()!
        saved = max(0, simd_length(velocity) - sqrt(max(0, simd_length_squared(last.velocity) + 2 * b.mu * (1 / simd_length(place) - 1 / r))))
    }

    /// Later passes that bring the high point down to a height in km over the ground. Each is aimed so that it halves that height. Small burns at the high points set the depth of the next pass, and the last one lifts the low point out of the air.
    /// Gives the number of passes, the days and the sum of those burns in km/s. Nil without an orbit.
    public func passes(to target: Double, loading: Double) -> (count: Int, days: Double, trim: Double)? {
        guard outcome == .captured else { return nil }
        let b = Catalog.body(body), top = b.radius + AtmosphereProfile.of(body)!.top
        var held = low, high = high, n = 1, t = seconds, trim = 0.0
        func slow(_ low: Double, _ high: Double) -> Double { sqrt(b.mu * (2 / high - 2 / (low + high))) }
        while high - b.radius > target * 1.02, n < 40 {
            let want = b.radius + max(target, (high - b.radius) / 2)
            var under = b.radius, over = min(top - 0.5, high), best: AerobrakePass?, aim = held
            for _ in 0..<22 {
                let h = (under + over) / 2, p = AerobrakePass(body, low: h, high: high, loading: loading)
                if p.outcome == .captured, p.high >= want { over = h; best = p; aim = h } else { under = h }
            }
            guard let next = best, next.high < high else { return nil }
            t += 2 * .pi * sqrt(pow((aim + high) / 2, 3) / b.mu); trim += abs(slow(aim, high) - slow(held, high))
            held = next.low; high = next.high; n += 1
        }
        return (n, t / Astro.day, trim + abs(slow(b.radius + target, high) - slow(held, high)))
    }

    /// How far the ship must lean to be braked as planned, in degrees above the flow. It leans to the side and keeps still, the air turns with the world, and the lift bends the path sideways, so the angle is found by flying it.
    public func lean(x: Vec3, y: Vec3, mass: Double, at time: SimulationTime) -> Double {
        let b = Catalog.body(body), air = AtmosphereProfile.of(body)!, n = x.cross(y), low = samples.min { $0.height < $1.height }!, along = (x * low.velocity.x + y * low.velocity.y).normalizedOrZero, last = samples.last!
        let goal = simd_length_squared(last.velocity) / 2 - b.mu / simd_length(last.place), spin = b.pole * (b.spin.radians / Astro.day), gust = air.wind / 1000 * (b.spin < 0 ? -1 : 1)
        func energy(_ a: Double) -> Double {
            let turn = simd_quatd.looking(along: along * cos(a) + n * sin(a), up: n * cos(a) - along * sin(a)), back = turn.inverse
            var r = x * samples[0].place.x + y * samples[0].place.y, v = x * samples[0].velocity.x + y * samples[0].velocity.y
            for _ in 0..<12_000 {
                let d = r.length, up = r / d, h = d - b.radius
                if h > air.top, r.dot(v) > 0 || h > air.top * 1.05 { break }
                if h < 0 { return -1e9 }
                let wind = spin.cross(r) + spin.normalizedOrZero.cross(up) * gust, w = v - wind, f = Aerodynamics.forces(air: back.act(w) * 1000, density: air.density(at: h), mass: mass), dt = 0.2
                v = wind + w / (1 + f.drag * w.length * 1000 * dt) + turn.act(f.lift) / 1000 * dt - up * (b.mu / (d * d) * dt); r = r + v * dt
            }
            return v.dot(v) / 2 - b.mu / r.length
        }
        var under = 0.1, over = 1.45
        for _ in 0..<14 { let a = (under + over) / 2; if energy(a) > goal { under = a } else { over = a } }
        return ((under + over) / 2).degrees
    }

    /// The way in from far away, as points of the plane, first point farthest out.
    public func approach(from far: Double, points n: Int = 90) -> [SIMD2<Double>] {
        let b = Catalog.body(body), low = b.radius + height, e = 1 + low * excess * excess / b.mu, l = low * (1 + e), first = simd_length(samples[0].place)
        func angle(_ r: Double) -> Double { -acos(((l / r - 1) / e).clamped(-1, 1)) }
        let a = angle(far), z = angle(first)
        return (0..<n).map { i in let x = a + (z - a) * Double(i) / Double(n - 1), r = l / (1 + e * cos(x)); return SIMD2(cos(x), sin(x)) * r }
    }
    /// The orbit after the pass: one full turn from its low point, with the place of its high point. Empty without one.
    public func orbit(points n: Int = 160) -> (path: [SIMD2<Double>], low: SIMD2<Double>, high: SIMD2<Double>)? {
        guard outcome == .captured, let s = samples.last else { return nil }
        let mu = Catalog.body(body).mu, r = simd_length(s.place), way = s.place * (simd_length_squared(s.velocity) / mu - 1 / r) - s.velocity * (simd_dot(s.place, s.velocity) / mu), e = simd_length(way)
        let axis = e > 1e-7 ? way / e : s.place / r, side = SIMD2(-axis.y, axis.x), a = (low + high) / 2, c = a * sqrt(max(0, 1 - e * e))
        let path = (0...n).map { i -> SIMD2<Double> in let E = 2 * Double.pi * Double(i) / Double(n); return axis * (a * (cos(E) - e)) + side * (c * sin(E)) }
        return (path, axis * low, axis * -high)
    }
}
