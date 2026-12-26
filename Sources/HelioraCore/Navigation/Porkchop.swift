import Foundation
import simd

/// Cost of a direct trip for every pair of a departure date and an arrival date.
public struct Porkchop: Sendable {
    public struct Cell: Hashable, Sendable {
        /// Characteristic energy in km²/s², arrival speed against the planet, and the burns at both ends in km/s.
        public var c3, arrivalExcess, departureBurn, arrivalBurn: Double
        public var total: Double { departureBurn + arrivalBurn }
    }
    public var origin, destination: BodyID
    public var departures, arrivals: [SimulationTime]
    /// Trips that cost more than this in km/s are left off the plot. The drive would burn for most of the way, which is no longer free fall.
    public static let dearest = 80.0
    /// Row after row of arrivals. Nil where no arc without full turns joins the dates.
    public var cells: [Cell?]
    /// Column and row of the cheapest trip.
    public var best: (column: Int, row: Int)?

    public subscript(_ column: Int, _ row: Int) -> Cell? { cells[row * departures.count + column] }

    public init(from a: BodyID, to b: BodyID, departures: ClosedRange<SimulationTime>, arrivals: ClosedRange<SimulationTime>, columns: Int = 96, rows: Int = 80, parking: Double? = nil) {
        origin = a; destination = b
        func spread(_ r: ClosedRange<SimulationTime>, _ n: Int) -> [SimulationTime] { (0..<n).map { r.lowerBound + (r.upperBound - r.lowerBound) * Double($0) / Double(max(1, n - 1)) } }
        let leave = spread(departures, columns), reach = spread(arrivals, rows)
        self.departures = leave; self.arrivals = reach
        let from = leave.map { Ephemeris.state(of: a, at: $0) }, to = reach.map { Ephemeris.state(of: b, at: $0) }
        let r1 = parking ?? VoyagePlan.parkingRadius(a), r2 = VoyagePlan.arrivalRadius(b), m1 = Catalog.body(a).mu, m2 = Catalog.body(b).mu
        var out = [Cell?](repeating: nil, count: columns * rows)
        out.withUnsafeMutableBufferPointer { p in
            // Each row is worked out on its own, and every one lands in its own place.
            nonisolated(unsafe) let cells = p
            DispatchQueue.concurrentPerform(iterations: rows) { j in
                for i in 0..<columns {
                    guard let leg = VoyageLeg(from: a, from[i], to: b, to[j], departure: leave[i], arrival: reach[j]) else { continue }
                    let x = leg.excessOut.length, y = leg.excessIn.length
                    let cell = Cell(c3: x * x, arrivalExcess: y, departureBurn: TransferPlanner.escapeBurn(excess: x, mu: m1, radius: r1), arrivalBurn: TransferPlanner.escapeBurn(excess: y, mu: m2, radius: r2))
                    if cell.total <= Porkchop.dearest { cells[j * columns + i] = cell }
                }
            }
        }
        cells = out
        if let k = out.indices.filter({ out[$0] != nil }).min(by: { out[$0]!.total < out[$1]!.total }) { best = (k % columns, k / columns) }
    }

    /// The plot around the cheapest launch window after a date.
    public static func window(from a: BodyID, to b: BodyID, after now: SimulationTime, columns: Int = 96, rows: Int = 80, parking: Double? = nil) -> Porkchop {
        let oa = Catalog.body(a), ob = Catalog.body(b), typical = HohmannTransfer(from: oa.semiMajorAxis, to: ob.semiMajorAxis, mu: Astro.sunMu).timeOfFlight
        let synodic = min(1 / max(abs(1 / oa.periodDays - 1 / ob.periodDays), 1e-9), 20 * min(oa.periodDays, ob.periodDays)) * Astro.day
        // A coarse look at a whole period of the two planets finds the window, and a close look around it makes the plot.
        let wide = Porkchop(from: a, to: b, departures: now...(now + synodic * 1.05), arrivals: (now + typical * 0.35)...(now + synodic * 1.05 + typical * 1.6), columns: 110, rows: 120, parking: parking)
        guard let k = wide.best else { return wide }
        let leave = wide.departures[k.column], reach = wide.arrivals[k.row], half = max(synodic * 0.13, 45 * Astro.day), tall = max(typical * 0.52, 40 * Astro.day)
        let first = max(now.seconds, leave.seconds - half), low = max(first + typical * 0.12, reach.seconds - tall)
        return Porkchop(from: a, to: b, departures: SimulationTime(seconds: first)...SimulationTime(seconds: first + 2 * half), arrivals: SimulationTime(seconds: low)...SimulationTime(seconds: max(reach.seconds, low) + tall), columns: columns, rows: rows, parking: parking)
    }

    /// The dates at a place on the plot, both from 0 to 1.
    public func dates(x: Double, y: Double) -> (departure: SimulationTime, arrival: SimulationTime) {
        func at(_ list: [SimulationTime], _ u: Double) -> SimulationTime { list[0] + (list[list.count - 1] - list[0]) * u.clamped(0, 1) }
        return (at(departures, x), at(arrivals, y))
    }
    /// The trip for a place on the plot, or nil where no arc joins the dates.
    public func plan(x: Double, y: Double) -> VoyagePlan? {
        let d = dates(x: x, y: y), plan = VoyagePlan(from: origin, to: destination, departure: d.departure, arrival: d.arrival)
        return plan.isValid && plan.budget().map { $0.total <= Porkchop.dearest } == true ? plan : nil
    }
    public var bestPlan: VoyagePlan? { best.map { VoyagePlan(from: origin, to: destination, departure: departures[$0.column], arrival: arrivals[$0.row]) } }
    /// Where a plan sits on the plot.
    public func place(of p: VoyagePlan) -> (x: Double, y: Double) {
        func share(_ list: [SimulationTime], _ t: SimulationTime) -> Double { (t - list[0]) / max(1, list[list.count - 1] - list[0]) }
        return (share(departures, p.departure), share(arrivals, p.arrival))
    }
}
