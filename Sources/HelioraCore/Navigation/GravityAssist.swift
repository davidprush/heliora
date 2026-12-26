import Foundation
import simd

/// Finds trips that borrow speed from a planet on the way.
public enum GravityAssist {
    public struct Route: Codable, Hashable, Sendable, Identifiable {
        public var bodies: [BodyID]
        /// How far ahead to look, in years.
        public var years: Double
        public init(_ bodies: [BodyID], years: Double) { self.bodies = bodies; self.years = years }
        public var id: String { bodies.map(\.rawValue).joined(separator: "-") }
        public var title: String { bodies.map(\.name).joined(separator: " → ") }
    }
    /// Routes that work often enough to look for.
    public static let routes = [Route([.earth, .venus, .mars], years: 6.4), Route([.earth, .mars, .jupiter], years: 9), Route([.earth, .jupiter, .saturn], years: 21), Route([.earth, .venus, .mercury], years: 4), Route([.earth, .jupiter, .uranus], years: 15), Route([.mars, .venus, .earth], years: 6.4)]

    public struct Solution: Hashable, Sendable {
        public var plan: VoyagePlan
        public var budget: VoyageBudget
        /// The cheapest direct trip in the same years, for comparison.
        public var direct: VoyagePlan?
        public var directTotal: Double?
        public var flyby: FlybyEstimate { budget.passes[0] }
        /// Positive when the pass saves propellant against the direct trip.
        public var saving: Double? { directTotal.map { $0 - budget.total } }
    }

    private struct Try { var cost = Double.infinity, t0 = 0.0, a = 0.0, b = 0.0 }

    /// The cheapest trip over a route after a date.
    public static func best(_ route: Route, after now: SimulationTime, parking: Double? = nil) -> Solution? {
        guard route.bodies.count == 3 else { return nil }
        let (o, m, d) = (route.bodies[0], route.bodies[1], route.bodies[2]), bo = Catalog.body(o), bm = Catalog.body(m), bd = Catalog.body(d)
        let first = HohmannTransfer(from: bo.semiMajorAxis, to: bm.semiMajorAxis, mu: Astro.sunMu).timeOfFlight, second = HohmannTransfer(from: bm.semiMajorAxis, to: bd.semiMajorAxis, mu: Astro.sunMu).timeOfFlight
        let r0 = parking ?? VoyagePlan.parkingRadius(o), r2 = VoyagePlan.arrivalRadius(d), span = route.years * 365.25 * Astro.day, sphere = Ephemeris.sphereOfInfluence[Catalog.position(of: m)]
        func cost(_ t0: Double, _ a: Double, _ b: Double) -> Double {
            guard t0 >= 0, a > 0.2 * first, b > 0.15 * second else { return .infinity }
            let s = now + t0, e = s + a, f = e + b
            guard let l1 = VoyageLeg(from: o, to: m, departure: s, arrival: e), let l2 = VoyageLeg(from: m, to: d, departure: e, arrival: f) else { return .infinity }
            let pass = FlybyEstimate(body: m, incoming: l1.excessIn, outgoing: l2.excessOut, margin: 1.06)
            // A slow way out stays under the planet's pull for a good part of the leg, and then two plain arcs no longer describe the trip.
            let slow = max(0, sphere / l2.excessOut.length / b - 0.05) * 40
            return slow + TransferPlanner.escapeBurn(excess: l1.excessOut.length, mu: bo.mu, radius: r0) + pass.burn * (pass.isFeasible ? 1 : 1.6) + TransferPlanner.escapeBurn(excess: l2.excessIn.length, mu: bd.mu, radius: r2)
        }
        let n = max(60, Int(span / Astro.day / 9)), u = 13, w = 15
        var found = [Try](repeating: Try(), count: n)
        found.withUnsafeMutableBufferPointer { p in
            nonisolated(unsafe) let slots = p
            DispatchQueue.concurrentPerform(iterations: n) { i in
                let t0 = span * Double(i) / Double(n - 1)
                var best = Try()
                for j in 0..<u { for k in 0..<w {
                    let a = first * (0.55 + 1.05 * Double(j) / Double(u - 1)), b = second * (0.35 + 1.25 * Double(k) / Double(w - 1)), c = cost(t0, a, b)
                    if c < best.cost { best = Try(cost: c, t0: t0, a: a, b: b) }
                } }
                slots[i] = best
            }
        }
        // The best few places are followed downhill, each one apart from the others.
        var starts: [Try] = []
        for t in found.sorted(by: { $0.cost < $1.cost }) where t.cost < .infinity && starts.count < 8 && !starts.contains(where: { abs($0.t0 - t.t0) < 60 * Astro.day }) { starts.append(t) }
        guard !starts.isEmpty else { return nil }
        starts.withUnsafeMutableBufferPointer { p in
            nonisolated(unsafe) let slots = p
            DispatchQueue.concurrentPerform(iterations: p.count) { i in
                var x = slots[i], step = Vec3(12 * Astro.day, first * 0.05, second * 0.05)
                for _ in 0..<400 where step.x > 0.02 * Astro.day {
                    var moved = false
                    for axis in 0..<3 { for sign in [1.0, -1.0] {
                        var y = x
                        switch axis { case 0: y.t0 += sign * step.x; case 1: y.a += sign * step.y; default: y.b += sign * step.z }
                        // Leaving later with the same pass date is the natural way downhill, so it is tried too.
                        var z = y
                        if axis == 0 { z.a = x.a - sign * step.x } else if axis == 1 { z.b = x.b - sign * step.y }
                        for var c in axis == 2 ? [y] : [y, z] { c.cost = cost(c.t0, c.a, c.b); if c.cost < x.cost { x = c; moved = true } }
                    } }
                    if !moved { step *= 0.6 }
                }
                slots[i] = x
            }
        }
        for t in starts.sorted(by: { $0.cost < $1.cost }) {
            let s = now + t.t0, e = s + t.a, f = e + t.b
            var plan = VoyagePlan(kind: .assist, bodies: route.bodies, times: [s, e, f], radii: [VoyagePlan.lowestPass(m), r2])
            guard let b = plan.budget(parking: r0), b.passes[0].isFeasible else { continue }
            plan.radii[0] = b.passes[0].periapsis
            var solution = Solution(plan: plan, budget: b)
            let wide = Porkchop(from: o, to: d, departures: now...(now + span), arrivals: (now + 0.35 * bestFlight(o, d))...(now + span + 1.5 * bestFlight(o, d)), columns: max(100, n / 2), rows: 130, parking: r0)
            if let k = wide.best {
                let day = Astro.day, c = wide.departures[k.column], a = wide.arrivals[k.row], near = Porkchop(from: o, to: d, departures: max(now, c + -24 * day)...(c + 24 * day), arrivals: (a + -60 * day)...(a + 60 * day), columns: 40, rows: 40, parking: r0)
                solution.direct = near.bestPlan; solution.directTotal = near.best.flatMap { near[$0.column, $0.row]?.total }
            }
            return solution
        }
        return nil
    }
    private static func bestFlight(_ a: BodyID, _ b: BodyID) -> Double { HohmannTransfer(from: Catalog.body(a).semiMajorAxis, to: Catalog.body(b).semiMajorAxis, mu: Astro.sunMu).timeOfFlight }
}
