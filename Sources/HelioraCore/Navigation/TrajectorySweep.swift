import Foundation
import simd

/// A field of trips that is worked out at once: every departure date against every arrival date, and with a planet on the way against every date of the pass too.
public struct SweepRequest: Hashable, Sendable {
    public var origin, destination: BodyID, via: BodyID?
    public var departures, arrivals: [SimulationTime]
    /// Dates of the pass. Empty for direct trips.
    public var passes: [SimulationTime]
    /// A second planet on the way, with the dates of its pass. Every date of the first pass is then tried with every date of the second.
    public var onward: BodyID?, laterPasses: [SimulationTime] = []
    /// Radii of the first and of the last orbit in km.
    public var parking, capture: Double

    public static let side = 128

    /// Dates from the start over a span of seconds, with arrivals wherever a free fall fits.
    public init(from a: BodyID, via m: BodyID? = nil, to b: BodyID, start: SimulationTime, span: Double, side n: Int = SweepRequest.side, parking: Double? = nil) {
        func hohmann(_ a: BodyID, _ b: BodyID) -> Double { HohmannTransfer(from: Catalog.body(a).semiMajorAxis, to: Catalog.body(b).semiMajorAxis, mu: Astro.sunMu).timeOfFlight }
        func spread(_ a: Double, _ b: Double) -> [SimulationTime] { (0..<n).map { start + (a + (b - a) * Double($0) / Double(n - 1)) } }
        origin = a; destination = b; via = m
        self.parking = parking ?? VoyagePlan.parkingRadius(a); capture = VoyagePlan.arrivalRadius(b)
        departures = spread(0, span)
        if let m {
            let first = hohmann(a, m), second = hohmann(m, b)
            passes = spread(first * 0.5, span + first * 1.5); arrivals = spread(first * 0.5 + second * 0.4, span + first * 1.4 + second * 1.4)
        } else { let t = hohmann(a, b); passes = []; arrivals = spread(t * 0.35, span + t * 1.7) }
    }
    /// A tour past two planets. Four lists of dates make tens of millions of trips, so each list is shorter.
    public init(tour a: BodyID, _ m: BodyID, _ w: BodyID, to b: BodyID, start: SimulationTime, span: Double, side n: Int = 64) {
        func hohmann(_ a: BodyID, _ b: BodyID) -> Double { HohmannTransfer(from: Catalog.body(a).semiMajorAxis, to: Catalog.body(b).semiMajorAxis, mu: Astro.sunMu).timeOfFlight }
        func spread(_ a: Double, _ b: Double, _ n: Int) -> [SimulationTime] { (0..<n).map { start + (a + (b - a) * Double($0) / Double(n - 1)) } }
        let x = hohmann(a, m), y = hohmann(m, w), z = hohmann(w, b), more = n * 3 / 2
        origin = a; destination = b; via = m; onward = w
        parking = VoyagePlan.parkingRadius(a); capture = VoyagePlan.arrivalRadius(b)
        departures = spread(0, span, n); passes = spread(x * 0.6, span + x * 1.3, more)
        laterPasses = spread(x * 0.6 + y * 0.6, span + x * 1.3 + y * 2.0, more); arrivals = spread(x * 0.6 + y * 0.6 + z * 0.5, span + x * 1.3 + y * 2.0 + z * 1.2, n)
    }
    /// The same field drawn close around one trip.
    public func zoomed(to p: VoyagePlan, by share: Double = 0.12) -> SweepRequest {
        func near(_ list: [SimulationTime], _ t: SimulationTime) -> [SimulationTime] { guard let a = list.first, let z = list.last, list.count > 1 else { return list }; let half = (z - a) * share / 2; return list.indices.map { t + half * (2 * Double($0) / Double(list.count - 1) - 1) } }
        var r = self
        r.departures = near(departures, p.departure); r.arrivals = near(arrivals, p.arrival)
        if p.times.count > 2 { r.passes = near(passes, p.times[1]) }
        if p.times.count > 3 { r.laterPasses = near(laterPasses, p.times[2]) }
        return r
    }
    /// Trips looked at: pairs of dates, or more with every pass.
    public var evaluations: Int { departures.count * arrivals.count * max(1, passes.count) * max(1, laterPasses.count) }
    /// Arcs between two worlds that have to be solved for it.
    public var arcs: Int { onward != nil ? (departures.count + laterPasses.count) * passes.count + laterPasses.count * arrivals.count : via == nil ? departures.count * arrivals.count : (departures.count + arrivals.count) * passes.count }
}

/// The numbers both solvers start from, in units of the astronomical unit and the Sun's pull, so single precision is enough.
public struct SweepTable: Sendable {
    public static let speed = sqrt(Astro.sunMu / Astro.au), time = Astro.au / speed
    /// Place, then time; velocity, then nothing.
    public var departures: [SIMD4<Float>], arrivals: [SIMD4<Float>], passes: [SIMD4<Float>]
    public var departureSpeeds: [SIMD4<Float>], arrivalSpeeds: [SIMD4<Float>], passSpeeds: [SIMD4<Float>]
    /// Pull over radius at both parking orbits in (km/s)², then the pull and lowest radius of the planet on the way in km, and the size of its reach.
    public var ends: SIMD2<Float>, pass: SIMD3<Float>
    /// The same for the second planet of a tour.
    public var later: [SIMD4<Float>] = [], laterSpeeds: [SIMD4<Float>] = [], laterPass = SIMD3<Float>.zero

    public init(_ r: SweepRequest) {
        let zero = r.departures[0]
        func table(_ id: BodyID, _ dates: [SimulationTime]) -> ([SIMD4<Float>], [SIMD4<Float>]) {
            let s = dates.map { Ephemeris.state(of: id, at: $0) }
            return (zip(s, dates).map { SIMD4(($0.position / Astro.au).float, Float(($1 - zero) / SweepTable.time)) }, s.map { SIMD4(($0.velocity / SweepTable.speed).float, 0) })
        }
        (departures, departureSpeeds) = table(r.origin, r.departures); (arrivals, arrivalSpeeds) = table(r.destination, r.arrivals)
        (passes, passSpeeds) = r.via.map { table($0, r.passes) } ?? ([], [])
        ends = SIMD2(Float(Catalog.body(r.origin).mu / r.parking), Float(Catalog.body(r.destination).mu / r.capture))
        func reach(_ id: BodyID) -> SIMD3<Float> { SIMD3(Float(Catalog.body(id).mu), Float(VoyagePlan.lowestPass(id) * 1.06), Float(Ephemeris.sphereOfInfluence[Catalog.position(of: id)])) }
        pass = r.via.map(reach) ?? .zero
        if let w = r.onward { (later, laterSpeeds) = table(w, r.laterPasses); laterPass = reach(w) }
    }
}

/// Costs over the field, one for each pair of departure and arrival.
public struct SweepResult: Sendable {
    public var request: SweepRequest
    /// Total burn and launch energy C3, arrival speed, and the place of the pass in its list of dates. With a second pass its place comes on top, in steps of 1,024. Row after row of arrivals. The total is infinite where no trip exists.
    public var cells: [SIMD4<Float>]
    /// Time from the finished dates to the finished costs.
    public var milliseconds: Double
    public var solver: String, usesGPU: Bool
    public init(request: SweepRequest, cells: [SIMD4<Float>], milliseconds: Double, solver: String, usesGPU: Bool) { self.request = request; self.cells = cells; self.milliseconds = milliseconds; self.solver = solver; self.usesGPU = usesGPU }

    public var best: (column: Int, row: Int, cell: SIMD4<Float>)? {
        var k = -1, least = Float.infinity
        for (i, c) in cells.enumerated() where c.x < least { least = c.x; k = i }
        return k < 0 ? nil : (k % request.departures.count, k / request.departures.count, cells[k])
    }
    /// Trips close to the best one in cost, spread over the departure dates.
    public func nearby(_ most: Int = 8, within share: Float = 1.15) -> [VoyagePlan] {
        guard let b = best else { return [] }
        let wide = request.departures.count
        var least = [(row: Int, cost: Float)](repeating: (0, .infinity), count: wide)
        for (i, c) in cells.enumerated() where c.x < least[i % wide].cost { least[i % wide] = (i / wide, c.x) }
        let good = least.indices.filter { least[$0].cost <= b.cell.x * share && $0 != b.column }
        guard good.count > most else { return good.compactMap { plan(column: $0, row: least[$0].row) } }
        return (0..<most).compactMap { let k = good[$0 * (good.count - 1) / max(most - 1, 1)]; return plan(column: k, row: least[k].row) }
    }
    public var perSecond: Double { milliseconds > 0 ? Double(request.evaluations) / milliseconds * 1000 : 0 }

    /// The trip at a place of the field.
    public func plan(column: Int, row: Int) -> VoyagePlan? {
        let c = cells[row * request.departures.count + column]
        guard c.x.isFinite else { return nil }
        if let m = request.via, let w = request.onward {
            let k = Int(c.w)
            return VoyagePlan(kind: .assist, bodies: [request.origin, m, w, request.destination], times: [request.departures[column], request.passes[k % 1024], request.laterPasses[k / 1024], request.arrivals[row]], radii: [VoyagePlan.lowestPass(m), VoyagePlan.lowestPass(w), request.capture])
        }
        guard let m = request.via else { return VoyagePlan(from: request.origin, to: request.destination, departure: request.departures[column], arrival: request.arrivals[row]) }
        return VoyagePlan(kind: .assist, bodies: [request.origin, m, request.destination], times: [request.departures[column], request.passes[Int(c.w)], request.arrivals[row]], radii: [VoyagePlan.lowestPass(m), request.capture])
    }
    /// The best trip with its dates moved in ever smaller steps until the burn, worked out in double precision, stops falling.
    public func polished() -> VoyagePlan? {
        guard let b = best, var p = plan(column: b.column, row: b.row), var least = p.budget(parking: request.parking)?.total else { return nil }
        var step = max((request.departures.last! - request.departures[0]) / Double(max(request.departures.count - 1, 1)), Astro.day)
        while step > 0.02 * Astro.day {
            var moved = false
            for i in p.times.indices { for s in [step, -step] {
                var q = p; q.times[i] = q.times[i] + s
                guard zip(q.times, q.times.dropFirst()).allSatisfy({ $1 - $0 > 5 * Astro.day }), q.times[0] >= request.departures[0], let t = q.budget(parking: request.parking)?.total, t < least else { continue }
                p = q; least = t; moved = true
            } }
            if !moved { step *= 0.5 }
        }
        return p
    }
    /// The same field in the form that the porkchop plot draws.
    public var plot: Porkchop { Porkchop(sweep: self) }
}

extension Porkchop {
    init(sweep s: SweepResult) {
        let r = s.request
        origin = r.origin; destination = r.destination; departures = r.departures; arrivals = r.arrivals
        let top = Float(Porkchop.dearest), first = Double(Catalog.body(r.origin).mu / r.parking)
        cells = s.cells.map { c in
            guard c.x <= top else { return nil }
            let leave = sqrt(Double(c.y) + 2 * first) - first.squareRoot()
            return Cell(c3: Double(c.y), arrivalExcess: Double(c.z), departureBurn: leave, arrivalBurn: Double(c.x) - leave)
        }
        best = s.best.flatMap { cells[$0.row * r.departures.count + $0.column] == nil ? nil : ($0.column, $0.row) }
    }
}

public protocol TrajectorySweeper: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    func sweep(_ request: SweepRequest) throws -> SweepResult
}

/// The rules of the sweep in single precision. SweepKernels in HelioraMLX holds the same ones for the graphics chip.
enum SweepRules {
    static func stumpff(_ z: Float) -> (c: Float, s: Float) {
        if z > 0.5 { let q = z.squareRoot(); return ((1 - cos(q)) / z, (q - sin(q)) / (q * z)) }
        if z < -0.5 { let q = (-z).squareRoot(); return ((cosh(q) - 1) / -z, (sinh(q) - q) / (q * -z)) }
        return (0.5 - z * (1 / 24 - z * (1 / 720 - z / 40_320)), 1 / 6 - z * (1 / 120 - z * (1 / 5040 - z / 362_880)))
    }
    /// Lambert's problem without full turns, by halving the bracket of the universal variable. The pull is 1.
    static func lambert(_ r1: SIMD3<Float>, _ r2: SIMD3<Float>, _ v1: SIMD3<Float>, _ seconds: Float) -> (SIMD3<Float>, SIMD3<Float>)? {
        guard seconds > 1e-4 else { return nil }
        let a = simd_length(r1), b = simd_length(r2), way = simd_cross(r1, r2), up = simd_cross(r1, v1), cosine = min(1, max(-1, simd_dot(r1, r2) / (a * b)))
        var sine = simd_length(way) / (a * b); if simd_dot(way, up) < 0 { sine = -sine }
        guard 1 - cosine > 1e-6 else { return nil }
        let A = sine * (a * b / (1 - cosine)).squareRoot()
        guard abs(A) > 2e-3 * (a * b).squareRoot() else { return nil }
        var lo: Float = -400, hi: Float = 39.46
        func time(_ z: Float) -> (t: Float, y: Float) { let (c, s) = stumpff(z), y = a + b + A * (z * s - 1) / c.squareRoot(); return y > 0 ? (y / c * (y / c).squareRoot() * s + A * y.squareRoot(), y) : (-1, y) }
        guard time(hi).t > seconds else { return nil }
        for _ in 0..<32 { let m = (lo + hi) * 0.5; if time(m).t > seconds { hi = m } else { lo = m } }
        let y = time((lo + hi) * 0.5).y
        guard y > 0 else { return nil }
        let f = 1 - y / a, g = A * y.squareRoot(), gd = 1 - y / b
        return ((r2 - f * r1) / g, (gd * r2 - r1) / g)
    }
    static func burn(_ excess2: Float, _ end: Float) -> Float { (excess2 + 2 * end).squareRoot() - end.squareRoot() }

    /// Burn at a pass, from the speeds against the planet in km/s.
    static func pass(_ vin: SIMD3<Float>, _ vout: SIMD3<Float>, _ planet: SIMD3<Float>, _ after: Float) -> Float {
        let i2 = max(simd_length_squared(vin), 1e-6), o2 = max(simd_length_squared(vout), 1e-6), vi = i2.squareRoot(), vo = o2.squareRoot(), mu = planet.x, low = planet.y
        let need = acos(min(1, max(-1, simd_dot(vin, vout) / (vi * vo)))), most = asin(1 / (1 + low * i2 / mu)) + asin(1 / (1 + low * o2 / mu)), short = max(0, need - most)
        let near = min(max(mu / (vi * vo) * (1 / max(sin(need * 0.5), 1e-4) - 1), low), planet.z * 0.8)
        let even = abs((i2 + 2 * mu / near).squareRoot() - (o2 + 2 * mu / near).squareRoot()) + 2 * min(vi, vo) * sin(min(short, .pi) * 0.5)
        return even * (short < 0.002 ? 1 : 1.6) + max(0, planet.z / vo / after - 0.05) * 40
    }
}

/// Plain Swift solver over four cores.
public final class CPUTrajectorySweeper: TrajectorySweeper {
    public let name = "Swift CPU", usesGPU = false
    public init() {}
    public func sweep(_ r: SweepRequest) -> SweepResult {
        let t = SweepTable(r), began = DispatchTime.now().uptimeNanoseconds, n = r.departures.count, rows = r.arrivals.count, V = Float(SweepTable.speed), T = Float(SweepTable.time), nothing = SIMD4<Float>(.infinity, 0, 0, 0)
        func xyz(_ v: SIMD4<Float>) -> SIMD3<Float> { SIMD3(v.x, v.y, v.z) }
        /// Excess speeds at both ends of every arc in km/s, or nil.
        func legs(_ p: [SIMD4<Float>], _ pv: [SIMD4<Float>], _ q: [SIMD4<Float>], _ qv: [SIMD4<Float>]) -> [(SIMD3<Float>, SIMD3<Float>)?] {
            [(SIMD3<Float>, SIMD3<Float>)?](unsafeUninitializedCapacity: p.count * q.count) { out, count in
                nonisolated(unsafe) let out = out
                DispatchQueue.concurrentPerform(iterations: q.count) { j in for i in p.indices {
                    let v = SweepRules.lambert(xyz(p[i]), xyz(q[j]), xyz(pv[i]), q[j].w - p[i].w)
                    (out.baseAddress! + j * p.count + i).initialize(to: v.map { (($0.0 - xyz(pv[i])) * V, ($0.1 - xyz(qv[j])) * V) })
                } }
                count = p.count * q.count
            }
        }
        var cells = [SIMD4<Float>](repeating: nothing, count: n * rows)
        if r.via == nil {
            let l = legs(t.departures, t.departureSpeeds, t.arrivals, t.arrivalSpeeds)
            for k in cells.indices { if let (a, b) = l[k] { let c3 = simd_length_squared(a), e = simd_length_squared(b); cells[k] = SIMD4(SweepRules.burn(c3, t.ends.x) + SweepRules.burn(e, t.ends.y), c3, e.squareRoot(), 0) } }
        } else if r.onward != nil {
            let first = legs(t.departures, t.departureSpeeds, t.passes, t.passSpeeds), middle = legs(t.passes, t.passSpeeds, t.later, t.laterSpeeds), last = legs(t.later, t.laterSpeeds, t.arrivals, t.arrivalSpeeds), m = t.passes.count, w = t.later.count
            cells.withUnsafeMutableBufferPointer { p in
                nonisolated(unsafe) let out = p
                DispatchQueue.concurrentPerform(iterations: rows) { j in for i in 0..<n {
                    var best = nothing
                    for l in 0..<w {
                        guard let c = last[j * w + l] else { continue }
                        let e = simd_length_squared(c.1), stop = SweepRules.burn(e, t.ends.y), after = (t.arrivals[j].w - t.later[l].w) * T
                        for k in 0..<m {
                            guard let a = first[k * n + i], let b = middle[l * m + k] else { continue }
                            let c3 = simd_length_squared(a.0), so = SweepRules.burn(c3, t.ends.x) + stop
                            guard so < best.x else { continue }
                            let total = so + SweepRules.pass(a.1, b.0, t.pass, (t.later[l].w - t.passes[k].w) * T) + SweepRules.pass(b.1, c.0, t.laterPass, after)
                            if total < best.x { best = SIMD4(total, c3, e.squareRoot(), Float(k + 1024 * l)) }
                        }
                    }
                    out[j * n + i] = best
                } }
            }
        } else {
            let first = legs(t.departures, t.departureSpeeds, t.passes, t.passSpeeds), second = legs(t.passes, t.passSpeeds, t.arrivals, t.arrivalSpeeds), m = t.passes.count
            let mu = t.pass.x, low = t.pass.y, maxR = t.pass.z, maxNear = maxR * 0.8
            // Precompute per-(i,k) and per-(j,k) departure/arrival and flyby trig terms once, and sort firstByI by burn for exact branch-and-bound pruning.
            struct FirstLeg { var k: Int32; var c3: Float; var burn: Float; var i2: Float; var vi: Float; var asinIn: Float; var vInUnit: SIMD3<Float> }
            struct SecondLeg { var valid: Bool; var baseBurn: Float; var eSqrt: Float; var o2: Float; var vo: Float; var asinOut: Float; var vOutUnit: SIMD3<Float> }
            let firstByI: [[FirstLeg]] = (0..<n).map { i in
                var list: [FirstLeg] = []
                list.reserveCapacity(m)
                for k in 0..<m {
                    guard let a = first[k * n + i] else { continue }
                    let c3 = simd_length_squared(a.0)
                    let i2 = max(simd_length_squared(a.1), 1e-6), vi = i2.squareRoot()
                    list.append(FirstLeg(k: Int32(k), c3: c3, burn: SweepRules.burn(c3, t.ends.x), i2: i2, vi: vi, asinIn: asin(1 / (1 + low * i2 / mu)), vInUnit: a.1 / vi))
                }
                list.sort { $0.burn != $1.burn ? $0.burn < $1.burn : $0.k < $1.k }
                return list
            }
            let emptySecond = SecondLeg(valid: false, baseBurn: .infinity, eSqrt: 0, o2: 1, vo: 1, asinOut: 0, vOutUnit: .zero)
            var minSecondBurn = [Float](repeating: .infinity, count: rows)
            let secondPre = [SecondLeg](unsafeUninitializedCapacity: rows * m) { buf, count in
                for j in 0..<rows {
                    let tArr = t.arrivals[j].w
                    var rowMin: Float = .infinity
                    for k in 0..<m {
                        if let b = second[j * m + k] {
                            let e = simd_length_squared(b.1)
                            let o2 = max(simd_length_squared(b.0), 1e-6), vo = o2.squareRoot()
                            let after = (tArr - t.passes[k].w) * T
                            let baseBurn = SweepRules.burn(e, t.ends.y) + max(0, maxR / vo / after - 0.05) * 40
                            if baseBurn < rowMin { rowMin = baseBurn }
                            (buf.baseAddress! + j * m + k).initialize(to: SecondLeg(valid: true, baseBurn: baseBurn, eSqrt: e.squareRoot(), o2: o2, vo: vo, asinOut: asin(1 / (1 + low * o2 / mu)), vOutUnit: b.0 / vo))
                        } else {
                            (buf.baseAddress! + j * m + k).initialize(to: emptySecond)
                        }
                    }
                    minSecondBurn[j] = rowMin
                }
                count = rows * m
            }
            cells.withUnsafeMutableBufferPointer { p in
                nonisolated(unsafe) let out = p
                DispatchQueue.concurrentPerform(iterations: rows) { j in
                    let minRow = minSecondBurn[j]
                    guard minRow.isFinite else { return }
                    let rowBase = j * m
                    for i in 0..<n {
                        let aList = firstByI[i]
                        guard !aList.isEmpty else { continue }
                        var best = nothing
                        for a in aList {
                            if a.burn + minRow >= best.x { break }
                            let b = secondPre[rowBase + Int(a.k)]
                            guard b.valid else { continue }
                            let base = a.burn + b.baseBurn
                            if base >= best.x { continue }
                            let need = acos(min(1, max(-1, simd_dot(a.vInUnit, b.vOutUnit))))
                            let short = max(0, need - (a.asinIn + b.asinOut))
                            let near = min(max(mu / (a.vi * b.vo) * (1 / max(sin(need * 0.5), 1e-4) - 1), low), maxNear)
                            let twoMuOverNear = 2 * mu / near
                            let even = abs((a.i2 + twoMuOverNear).squareRoot() - (b.o2 + twoMuOverNear).squareRoot()) + 2 * min(a.vi, b.vo) * sin(min(short, .pi) * 0.5)
                            let total = base + even * (short < 0.002 ? 1 : 1.6)
                            if total < best.x { best = SIMD4(total, a.c3, b.eSqrt, Float(a.k)) }
                        }
                        out[j * n + i] = best
                    }
                }
            }
        }
        return SweepResult(request: r, cells: cells, milliseconds: Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6, solver: name, usesGPU: false)
    }
}
