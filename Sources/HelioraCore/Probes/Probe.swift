import Foundation
import simd

/// Where a probe goes when it leaves the bay.
public enum ProbeAim: Codable, Hashable, Sendable {
    case ahead, prograde, retrograde, normal, antinormal, radialOut, radialIn
    /// A close pass of a body. The kick stage gives whatever that takes, up to its limit.
    case flyby(BodyID)
    public static let directions: [ProbeAim] = [.ahead, .prograde, .retrograde, .normal, .antinormal, .radialOut, .radialIn]
    public var title: String {
        switch self {
        case .ahead: "Nose"
        case .prograde: "Prograde"
        case .retrograde: "Retrograde"
        case .normal: "Normal"
        case .antinormal: "Anti-normal"
        case .radialOut: "Radial out"
        case .radialIn: "Radial in"
        case .flyby(let id): "Flyby of \(id.name)"
        }
    }
}

/// A small instrument carrier on its own path. Once released it only falls.
public struct Probe: Codable, Hashable, Sendable, Identifiable {
    public struct Pass: Codable, Hashable, Sendable {
        public var body: BodyID
        /// Lowest altitude over the mean radius in km, speed there in km/s, and when.
        public var altitude, speed: Double
        public var time: SimulationTime
        /// Megabits collected near this body.
        public var data: Double
    }
    public var id: Int
    public var free: FreeBody
    public var launched: SimulationTime
    public var aim: ProbeAim
    /// Velocity it left with against the ship, in km/s and ecliptic axes.
    public var separation: Vec3
    public var passes: [Pass] = []
    /// The body it hit, if it did.
    public var impact: BodyID?
    /// The same probe without the push of sunlight, for comparison. It is there only while sunlight pushes.
    public var twin: FreeBody?

    public var name: String { "Probe \(id)" }
    /// Megabits collected in all.
    public var data: Double { passes.reduce(0) { $0 + $1.data } }
    public var isActive: Bool { impact == nil }

    /// Megabits a second at a distance from a body's centre. It falls off once the disc no longer fills the cameras.
    public static func dataRate(distance: Double, radius: Double) -> Double { let x = 6 * radius / max(distance, radius); return 2.4 * min(1, x * x) }
    /// Kick stage limit in km/s.
    public static let kick = 8.0
    /// Speed of the release springs in km/s.
    public static let spring = 0.002
    public static let limit = 8
}

public struct ProbeFleet: Codable, Hashable, Sendable {
    public var probes: [Probe] = []
    public var next = 1
    public var selected: Int?
    public init() {}
}

/// Live figures of a probe for its panel.
public struct ProbeTelemetry: Hashable, Sendable {
    public var reference: BodyID
    public var altitude, speed, rangeToShip, rangeToEarth: Double
    /// One-way signal time to Earth in seconds, and temperature in kelvin.
    public var signalDelay, temperature: Double
    public var dataRate: Double
    /// Push of sunlight now in km/s², and how far it has carried the probe from the path without it in km. Nil while sunlight does not push.
    public var push: Double?
    public var drift: Double?
}

extension Simulation {
    public func telemetry(of p: Probe) -> ProbeTelemetry {
        let s = p.free.state(in: ephemeris), body = Catalog.body(p.free.reference), r = p.free.local.position.length, earth = (ephemeris[.earth].position - s.position).length
        var light: (push: Double, drift: Double)?
        if perturbations.sunlight, let gap = drift(of: p) { light = ((SunPressure.acceleration(at: s.position, on: perturbations.probe) * Eclipse.sunlight(at: s.position, in: ephemeris).view.share).length, gap.length) }
        return ProbeTelemetry(reference: body.id, altitude: r - body.radius, speed: p.free.local.velocity.length, rangeToShip: (s.position - shipState.position).length, rangeToEarth: earth, signalDelay: earth / Observation.speedOfLight,
                              temperature: 262 / sqrt(max(s.position.length / Astro.au, 0.01)), dataRate: p.isActive ? Probe.dataRate(distance: r, radius: body.radius) * (body.id == .sol ? 0.02 : 1) : 0, push: light?.push, drift: light?.drift)
    }
    /// How far sunlight has carried a probe from the path without it, in km and ecliptic axes.
    public func drift(of p: Probe) -> Vec3? { p.twin.map { p.free.state(in: ephemeris).position - $0.state(in: ephemeris).position } }

    /// Gives every probe a twin that feels no sunlight when sunlight is switched on, and takes them away again.
    func pairProbes() {
        guard let count = fleet?.probes.count else { return }
        for i in 0..<count {
            if !perturbations.sunlight { fleet!.probes[i].twin = nil } else if fleet!.probes[i].twin == nil, fleet!.probes[i].isActive { fleet!.probes[i].twin = fleet!.probes[i].free }
        }
    }

    func applyProbe(_ command: ShipCommand) -> CommandOutcome {
        switch command {
        case .launchProbe(let aim, let speed):
            guard speed.isFinite, speed >= 0, speed <= Probe.kick else { return .refused("The kick stage gives up to \(Readout.speed(Probe.kick)).") }
            guard !surface.isLanded, surface.assist == nil else { return .refused("Climb to orbit first.") }
            guard !isDocked else { return .refused("Undock first.") }
            var fleet = self.fleet ?? ProbeFleet()
            guard fleet.probes.count < Probe.limit else { return .refused("Eight probes are out. Remove one first.") }
            var out = Vec3.zero
            let f = ManeuverNode.frame(ship.local), push = max(speed, Probe.spring)
            switch aim {
            case .ahead: out = ship.forward * push
            case .prograde: out = f.prograde * push
            case .retrograde: out = -f.prograde * push
            case .normal: out = f.normal * push
            case .antinormal: out = -f.normal * push
            case .radialOut: out = f.radial * push
            case .radialIn: out = -f.radial * push
            case .flyby(let id):
                switch probeCourse(to: id) {
                case .success(let v): out = v
                case .failure(let why): return .refused(why.sentence)
                }
            }
            // It starts just outside the bay, on the side it leaves to.
            let place = ship.local.position + (out.length > 0 ? out.normalizedOrZero : ship.forward) * 0.045
            var new = Probe(id: fleet.next, free: FreeBody(local: StateVector(position: place, velocity: ship.local.velocity + out), reference: ship.reference), launched: time, aim: aim, separation: out)
            if perturbations.sunlight { new.twin = new.free }
            fleet.probes.append(new)
            fleet.selected = fleet.next
            fleet.next += 1
            self.fleet = fleet
            emit(.probeReleased(fleet.next - 1))
        case .selectProbe(let id):
            guard id == nil || fleet?.probes.contains(where: { $0.id == id }) == true else { return .refused("That probe is gone.") }
            fleet?.selected = id
        case .removeProbe(let id):
            guard let i = fleet?.probes.firstIndex(where: { $0.id == id }) else { return .refused("That probe is gone.") }
            fleet!.probes.remove(at: i)
            if fleet!.selected == id { fleet!.selected = fleet!.probes.last?.id }
        default: break
        }
        return .applied
    }

    struct Reason: Error { var sentence: String }

    /// The release velocity that leads to a close pass of a body.
    private func probeCourse(to id: BodyID) -> Result<Vec3, Reason> {
        guard id != .sol else { return .failure(Reason(sentence: "A probe to the Sun needs far more speed than a kick stage gives.")) }
        let target = Catalog.body(id), low = VoyagePlan.lowestPass(id)
        if id == ship.reference {
            // Passing here already: only the lowest point changes, with the smallest push along the ground.
            let mu = target.mu, r = ship.local.position, d = r.length, up = r / d, v = ship.local.velocity, radial = v.dot(up)
            guard d > low * 1.02 else { return .failure(Reason(sentence: "The ship is already as low as a probe can pass.")) }
            // Angular momentum that touches the lowest point with the present climb rate.
            let side = v - up * radial, best = sqrt((radial * radial + 2 * mu / low - 2 * mu / d) / (d * d / (low * low) - 1)), way = side.length > 1e-6 ? side.normalizedOrZero : up.anyPerpendicular
            let dv = way * (best - side.length)
            guard dv.length <= Probe.kick else { return .failure(Reason(sentence: "That pass needs \(Readout.speed(dv.length)). The kick stage gives up to \(Readout.speed(Probe.kick)).")) }
            return .success(dv)
        }
        guard target.parent == ship.reference else { return .failure(Reason(sentence: "\(id.name) does not orbit \(ship.reference.name). Release the probe where both share a centre.")) }
        let here = ship.local, best = probeArc(to: id, from: here, at: time, steps: 140)
        guard best.cost <= Probe.kick else {
            let better = probeWindow(to: id).map { " In \(Readout.duration($0.wait)) it takes \(Readout.speed($0.speed))." } ?? ""
            return .failure(Reason(sentence: (best.cost.isFinite ? "\(id.name) needs \(Readout.speed(best.cost)) from here. The kick stage gives up to \(Readout.speed(Probe.kick))." : "The planet is in the way to \(id.name) from here.") + better))
        }
        let start = FreeBody(local: StateVector(position: here.position, velocity: best.velocity), reference: ship.reference)
        let aim = CourseCorrection.offset(speed: best.arrival.length, incoming: best.arrival, side: best.arrival.cross(Vec3(0, 0, 1)), periapsis: low * 1.15, mu: target.mu)
        guard let fix = CourseCorrection.solve(start, at: time, arrival: time + best.seconds, target: id, offset: aim, rounds: 9, limit: 1.5, field: ForceField(perturbations, perturbations.probe)) else { return .failure(Reason(sentence: "There is no steady course to \(id.name) from here.")) }
        let out = best.velocity + fix.change - here.velocity
        guard out.length <= Probe.kick else { return .failure(Reason(sentence: "\(id.name) needs \(Readout.speed(out.length)) from here. The kick stage gives up to \(Readout.speed(Probe.kick)).")) }
        return .success(out)
    }

    /// The best moment on the next turn to send a probe to a body, and the speed it takes then.
    public func probeWindow(to id: BodyID) -> (wait: Double, speed: Double)? {
        guard Catalog.body(id).parent == ship.reference else { return nil }
        let el = orbit, mu = Catalog.body(ship.reference).mu
        guard el.isBound else { return nil }
        let turns = (0..<48).map { k -> (wait: Double, speed: Double) in
            let t = el.period * Double(k) / 48
            return (t, probeArc(to: id, from: Kepler.propagate(ship.local, mu: mu, seconds: t), at: time + t, steps: 36).cost)
        }
        return turns.min { $0.speed < $1.speed }.flatMap { $0.speed <= Probe.kick * 0.97 ? $0 : nil }
    }

    /// The cheapest arc from a place to a body that shares the ship's centre.
    private func probeArc(to id: BodyID, from here: StateVector, at now: SimulationTime, steps: Int) -> (cost: Double, seconds: Double, velocity: Vec3, arrival: Vec3) {
        let mu = Catalog.body(ship.reference).mu, typical = HohmannTransfer(from: here.position.length, to: Catalog.body(id).semiMajorAxis, mu: mu).timeOfFlight
        let clear = Catalog.body(ship.reference).radius * 1.002 + (GroundModel.of(ship.reference)?.ceiling ?? 0)
        var best = (cost: Double.infinity, seconds: 0.0, velocity: Vec3.zero, arrival: Vec3.zero)
        for k in 0..<steps {
            let t = typical * (0.12 + 1.6 * Double(k) / Double(steps - 1)), sky = EphemerisSnapshot(time: now + t), goal = sky[id] - sky[ship.reference]
            for sign in [1.0, -1.0] {
                guard let w = Kepler.lambert(from: here.position, to: goal.position, seconds: t, mu: mu, normal: here.position.cross(here.velocity) * sign) else { continue }
                let cost = (w.departure - here.velocity).length
                // A path that still has to come around the low side must clear the ground.
                if w.departure.dot(here.position) < 0, OrbitalElements(state: StateVector(position: here.position, velocity: w.departure), mu: mu).periapsis < clear { continue }
                if cost < best.cost { best = (cost, t, w.departure, w.arrival - goal.velocity) }
            }
        }
        return best
    }

    /// Every probe falls on to the present time and records what it passes.
    func stepProbes(since start: SimulationTime) {
        guard let count = fleet?.probes.count, count > 0, time > start else { return }
        let field = ForceField(perturbations, perturbations.probe), fineness = field == nil ? 0.04 : 0.02
        for i in 0..<count where fleet!.probes[i].isActive {
            var p = fleet!.probes[i], last = start, passed: BodyID?
            let released = max(start, p.launched)
            guard released < time else { continue }
            last = released
            if let twin = p.twin { p.twin = NBody.fly(twin, from: released, to: time, fineness: fineness, field: field?.withoutSunlight) }
            p.free = NBody.fly(p.free, from: released, to: time, fineness: fineness, field: field) { t, b, _ in
                let body = Catalog.body(b.reference), r = b.local.position.length, h = t - last
                last = t
                guard b.reference != .sol else { return true }
                if p.passes.last?.body != b.reference { p.passes.append(Probe.Pass(body: b.reference, altitude: .infinity, speed: 0, time: t, data: 0)); if p.passes.count > 24 { p.passes.removeFirst() } }
                let n = p.passes.count - 1
                p.passes[n].data += Probe.dataRate(distance: r, radius: body.radius) * h
                if r - body.radius < p.passes[n].altitude { p.passes[n].altitude = r - body.radius; p.passes[n].speed = b.local.velocity.length; p.passes[n].time = t }
                if r < body.radius { p.impact = b.reference; return false }
                return true
            }
            if p.passes.last?.altitude == .infinity { p.passes.removeLast() }
            if p.free.reference != fleet!.probes[i].free.reference, p.free.reference != .sol { passed = p.free.reference }
            fleet!.probes[i] = p
            if p.impact != nil { emit(.probeLost(p.id)) } else if let passed { emit(.probeArrived(p.id, passed)) }
        }
    }

    /// Carries the probes over a jump of the clock. Closed orbits go on turning, and probes on their way elsewhere are given up.
    func moveProbes(to t: SimulationTime) {
        guard let f = fleet, !f.probes.isEmpty else { return }
        var next = f
        next.probes = f.probes.compactMap { p in
            guard p.isActive else { return nil }
            let mu = Catalog.body(p.free.reference).mu, el = OrbitalElements(state: p.free.local, mu: mu)
            guard el.isBound, el.apoapsis < Ephemeris.sphereOfInfluence[Catalog.position(of: p.free.reference)] else { return nil }
            var p = p
            func moved(_ b: FreeBody) -> FreeBody {
                var b = b
                b.local = (perturbations.oblateness ? OrbitDrift(b.local, around: b.reference)?.carry(b.local, seconds: t - time) : nil) ?? Kepler.propagate(b.local, mu: Catalog.body(b.reference).mu, seconds: t - time)
                return b
            }
            p.free = moved(p.free)
            // The jump leaves out the push of sunlight, so the comparison starts again.
            if p.twin != nil { p.twin = p.free }
            return p
        }
        if !next.probes.contains(where: { $0.id == next.selected }) { next.selected = next.probes.last?.id }
        fleet = next
    }
    func setClock(_ t: SimulationTime) { moveProbes(to: t); setTime(t) }
}
