import Foundation
import simd

public enum DockingPhase: String, Codable, Sendable {
    case approach, soft, hard
    public var title: String {
        switch self {
        case .approach: "Approach"
        case .soft: "Soft capture"
        case .hard: "Hard dock"
        }
    }
}

/// Work at a station. It exists only from the moment a station is chosen until it is dropped.
public struct DockingState: Codable, Hashable, Sendable {
    public var station: StationID
    public var phase = DockingPhase.approach
    /// True while the flight computer brings the ship in.
    public var isGuided = false
    /// Seconds since the latches caught.
    public var latched = 0.0
    /// The latches stay open after an undocking until the ship has backed away.
    public var isArmed = true
    /// Where the ship was when the latches caught, in station axes against the berth, and its attitude error.
    var offset = Vec3.zero
    var tilt = SIMD4<Double>(0, 0, 0, 1)
    public init(station: StationID) { self.station = station }
    public var isCaptured: Bool { phase != .approach }
    /// Time from soft capture to hard dock in seconds.
    public static let drawIn = 6.0
}

/// Limits for a capture. A real pilot gets the same ones as the flight computer.
public enum DockingLimits {
    /// km, km, km/s and degrees.
    public static let axial = 0.000_35, lateral = 0.000_35, closing = 0.000_4, sideways = 0.000_15, angle = 4.0
}

/// What the docking display shows. Distances in km, speeds in km/s, angles in degrees.
public struct DockingReadings: Hashable, Sendable {
    public var station: StationID
    /// Straight distance from the nose ring to the port, and its part along the approach axis.
    public var range, axial: Double
    /// Offset from the axis to port and up, in station axes.
    public var lateral: SIMD2<Double>
    /// Positive while the gap closes.
    public var closing: Double
    public var drift: SIMD2<Double>
    /// Nose against the axis, and roll against the port.
    public var angle, roll: Double
    /// Where the nose points against the axis: to port and up.
    public var pointing: SIMD2<Double>
    public var isAligned: Bool { hypot(lateral.x, lateral.y) <= DockingLimits.lateral && angle <= DockingLimits.angle }
    public var isSafeSpeed: Bool { closing <= DockingLimits.closing && hypot(drift.x, drift.y) <= DockingLimits.sideways }
}

extension Simulation {
    public var isDocked: Bool { docking?.isCaptured == true }

    /// Relative state of the nose ring against the port in station axes.
    func dockingFrame(_ s: Station) -> (ring: Vec3, rate: Vec3, frame: simd_quatd) {
        let q = s.attitude(at: time), port = s.local(at: time), arm = ship.attitude.act(Vec3(Station.noseReach, 0, 0)), here = shipState - ephemeris[s.body]
        let gap = q.inverse.act(here.position + arm - port.position) - Station.port
        // Speed as felt on the station, which turns once an orbit to stay level.
        let spin = s.turnRate, d = here.position + arm - port.position
        let v = here.velocity + ship.attitude.act(ship.angularVelocity).cross(arm) - port.velocity - spin.cross(d)
        return (gap, q.inverse.act(v), q)
    }

    public func dockingReadings(_ id: StationID) -> DockingReadings {
        let s = id.station, f = dockingFrame(s), nose = f.frame.inverse.act(ship.forward), up = f.frame.inverse.act(ship.attitude.act(Vec3(0, 0, 1)))
        let away = f.ring.normalizedOrZero
        return DockingReadings(station: id, range: f.ring.length, axial: f.ring.x, lateral: [f.ring.y, f.ring.z], closing: f.ring.length > 0.02 ? -f.rate.dot(away) : -f.rate.x, drift: [f.rate.y, f.rate.z],
                               angle: acos((-nose.x).clamped(-1, 1)).degrees, roll: atan2(up.y, up.z).degrees, pointing: [atan2(nose.y, -nose.x).degrees, atan2(nose.z, -nose.x).degrees])
    }
    public var dockingReadings: DockingReadings? { docking.map { dockingReadings($0.station) } }

    // MARK: Commands

    func applyDocking(_ command: ShipCommand) -> CommandOutcome {
        switch command {
        case .station(let id):
            guard !isDocked else { return .refused("Undock first.") }
            guard id != docking?.station else { break }
            if voyage?.plan.kind == .rendezvous { return .refused("Cancel the rendezvous first.") }
            docking = id.map { DockingState(station: $0) }
        case .placeAtStation(let id, let distance):
            guard !isDocked else { return .refused("Undock first.") }
            guard distance.isFinite, (0.05...50).contains(distance) else { return .refused("Choose a distance from 50 m to 50 km.") }
            let s = id.station
            place(at: s.body, altitude: s.altitude)
            ship.local = s.approachPoint(distance, at: time)
            ship.attitude = s.berthAttitude(at: time)
            clearContacts()
            requestedWarp = 1
            docking = DockingState(station: id)
        case .dock(let on):
            guard var d = docking else { return .refused("Choose a station first.") }
            guard !d.isCaptured else { return .refused("The ship is already docked.") }
            guard on else { d.isGuided = false; docking = d; input.translation = .zero; break }
            guard voyage == nil, transfer == nil, !isBurningNode else { return .refused("The autopilot has the ship.") }
            guard ship.reference == d.station.station.body, dockingReadings(d.station).range < 60 else { return .refused("Fly to the station first. Docking starts within 60 km.") }
            guard ship.propellant > 0 else { return .refused("The tanks are empty.") }
            plan(nil)
            ship.throttle = 0; isPaused = false; hold = .stabilize
            surface.assist = nil; liftOutput = .zero
            d.isGuided = true; d.isArmed = true
            docking = d
        case .undock:
            guard var d = docking, d.isCaptured else { return .refused("The ship is not docked.") }
            d.phase = .approach; d.isGuided = false; d.isArmed = false; d.latched = 0
            docking = d
            // Springs push the ship away along the axis.
            ship.local.velocity += d.station.station.attitude(at: time).act(Vec3(0.000_25, 0, 0))
            ship.angularVelocity = ship.attitude.inverse.act(d.station.station.turnRate)
            hold = .free
            requestedWarp = 1
            emit(.undocked(d.station))
        default: break
        }
        return .applied
    }

    // MARK: Flight

    /// Longest step close to a station, or nil away from it.
    func dockingStep() -> Double? {
        guard let d = docking, !d.isCaptured, ship.reference == d.station.station.body else { return nil }
        let range = dockingFrame(d.station.station).ring.length
        if d.isGuided { return range < 0.3 ? 0.05 : 0.2 }
        return range < 0.3 ? 0.05 : range < 3 ? 0.5 : nil
    }

    /// The ship moves with the station while the latches hold it.
    func dockedStep(limit: Double) -> Double? {
        guard var d = docking, d.isCaptured else { return nil }
        let h = d.phase == .soft ? min(limit, 0.05) : limit
        ship.throttle = 0; usedThrottle = 0; rcsActivity = .zero; rotationActivity = .zero; properAcceleration = 0
        finishStep(seconds: h)
        if d.phase == .soft {
            d.latched += h
            if d.latched >= DockingState.drawIn {
                d.phase = .hard; d.offset = .zero; d.tilt = [0, 0, 0, 1]
                emit(.docked(d.station))
            }
        }
        docking = d
        holdAtBerth()
        return h
    }

    func holdAtBerth() {
        guard let d = docking, d.isCaptured else { return }
        let s = d.station.station, left = d.phase == .hard ? 0 : 1 - (d.latched / DockingState.drawIn).clamped(0, 1), ease = left * left * (3 - 2 * left)
        var berth = s.berth(at: time)
        berth.position += s.attitude(at: time).act(d.offset * ease)
        ship.reference = s.body
        ship.local = berth
        ship.attitude = (s.berthAttitude(at: time) * simd_slerp(simd_quatd(ix: 0, iy: 0, iz: 0, r: 1), simd_quatd(vector: d.tilt), ease)).normalized
        ship.angularVelocity = ship.attitude.inverse.act(s.turnRate)
    }

    /// Acceleration for the thrusters in km/s², and the turn towards the port. Nil when the pilot flies.
    func dockingCommand(seconds h: Double) -> Vec3? {
        guard let d = docking, d.isGuided, !d.isCaptured else { return nil }
        let s = d.station.station, f = dockingFrame(s), most = performance.rcsThrust / (specification.dryMass + ship.propellant) / 1000 * 0.8
        let off = Vec3(0, f.ring.y, f.ring.z), side = off.length, gate = 0.06
        // Behind the gate the ship lines up before it comes closer. Inside it, the cone narrows to the port.
        let straight = side < max(0.000_12, f.ring.x * 0.05)
        let goalX = f.ring.x > gate || !straight ? (straight ? 0 : max(gate, min(f.ring.x, gate + side * 0.5))) : 0
        func speed(_ distance: Double, _ top: Double) -> Double { min(top, sqrt(2 * most * 0.35 * distance), distance * 0.25) }
        var v = Vec3.zero
        let ahead = f.ring.x - goalX
        // Final contact speed is 0.12 m/s.
        v.x = goalX == 0 ? -max(speed(max(0, ahead), 0.02), 0.000_12) : -copysign(speed(abs(ahead), 0.02), ahead)
        if side > 1e-9 { v -= off / side * speed(side, 0.02) }
        // A ship that is behind the port first moves out to the side.
        if f.ring.x < 0, side < 0.12, side > 0.001 { v = off / side * 0.004 }
        // Until the nose points at the port the ship holds still along the axis.
        let nose = f.frame.inverse.act(ship.forward)
        if acos((-nose.x).clamped(-1, 1)).degrees > 3, f.ring.x < 0.2 { v.x = max(v.x, 0) }
        let want = f.frame.act((v - f.rate) / max(h, 0.4)), size = want.length
        return size > most ? want * (most / size) : want
    }

    /// Turns the whole attitude, roll as well, to the berth.
    func steerToBerth(seconds h: Double) {
        guard let d = docking else { return }
        let s = d.station.station
        var error = (ship.attitude.inverse * s.berthAttitude(at: time)).normalized
        if error.real < 0 { error = simd_quatd(vector: -error.vector) }
        let angle = 2 * atan2(error.imag.length, error.real), axis = error.imag.normalizedOrZero, limit = performance.angularAcceleration * 0.5
        let rate = min(0.12, sqrt(limit * angle), angle * 1.2)
        turn(towards: axis * rate + ship.attitude.inverse.act(s.turnRate), seconds: h, limit: limit)
        let w = ship.angularVelocity.length
        if w > 1e-9 { ship.attitude = (ship.attitude * simd_quatd(angle: w * h, axis: ship.angularVelocity / w)).normalized }
    }

    /// Latches the ship when it touches the port gently, and pushes it back when it does not.
    func checkContact() {
        guard var d = docking, !d.isCaptured, ship.reference == d.station.station.body else { return }
        let s = d.station.station, f = dockingFrame(s), side = hypot(f.ring.y, f.ring.z)
        if !d.isArmed { if f.ring.length > 0.004 { d.isArmed = true; docking = d } else { return } }
        guard f.ring.length < 0.4 else { return }
        let r = dockingReadings(d.station)
        if f.ring.x <= DockingLimits.axial, f.ring.x > -0.002, side <= DockingLimits.lateral, r.closing <= DockingLimits.closing, r.closing > -0.000_05, hypot(r.drift.x, r.drift.y) <= DockingLimits.sideways, r.angle <= DockingLimits.angle {
            d.phase = .soft; d.isGuided = false; d.latched = 0
            let berth = s.berth(at: time)
            d.offset = f.frame.inverse.act(ship.local.position - berth.position)
            d.tilt = (s.berthAttitude(at: time).inverse * ship.attitude).normalized.vector
            docking = d
            input = FlightInput(); ship.throttle = 0; requestedWarp = min(requestedWarp, 1)
            holdAtBerth()
            emit(.softCapture(d.station))
            return
        }
        // The hull may touch the port face or the body of the station, but not pass through them.
        guard f.ring.x < 0, f.ring.x > -2 * s.extent, side < Station.keepOut else { return }
        let face = f.ring.x > -0.006, out = face ? Vec3(1, 0, 0) : (side > 1e-9 ? Vec3(0, f.ring.y, f.ring.z) / side : Vec3(0, 0, 1)), into = f.rate.dot(out)
        ship.local.position += f.frame.act(out * (face ? -f.ring.x : Station.keepOut - side))
        guard into < 0 else { return }
        ship.local.velocity -= f.frame.act(out * (into * 1.3))
        if d.isGuided { d.isGuided = false; docking = d }
        emit(.stationContact(-into * 1000))
        if systems.rules.hasSystems, -into > 0.002 {
            strike(ImpactReport(energy: min(5e8, 0.5 * (specification.dryMass + ship.propellant) * into * into * 1e6), direction: Vec3(1, 0, 0), kind: .kinetic), direction: Vec3(1, 0, 0))
        }
    }
}

/// Finds a two-burn flight from the present orbit to a station.
public enum Rendezvous {
    /// The ship arrives on the approach axis at this distance from the port, in km.
    public static let holdDistance = 1.5

    public struct Solution: Sendable {
        public var plan: VoyagePlan
        public var departureBurn, arrivalBurn: Double
        public var total: Double { departureBurn + arrivalBurn }
    }
    public static func plan(from ship: StateVector, at now: SimulationTime, to id: StationID, burnRate: Double) -> Solution? {
        let s = id.station, body = Catalog.body(s.body), mu = body.mu, el = OrbitalElements(state: ship, mu: mu)
        guard el.isBound else { return nil }
        let turn = max(el.period, s.period), floor = body.radius + (GroundModel.of(s.body)?.ceiling ?? 0) + 25
        var best: Solution?
        func tryOne(_ wait: Double, _ flight: Double) {
            guard wait >= 150, flight > 0.1 * turn else { return }
            let a = Kepler.propagate(ship, mu: mu, seconds: wait), end = now + (wait + flight), b = s.approachPoint(holdDistance, at: end)
            guard let v = Kepler.lambert(from: a.position, to: b.position, seconds: flight, mu: mu, normal: a.position.cross(a.velocity)) else { return }
            let d1 = (v.departure - a.velocity).length, d2 = (v.arrival - b.velocity).length, cost = d1 + d2
            guard cost < best?.total ?? .infinity, flight > 2.2 * d1 / burnRate + 1.2 * d2 / burnRate + 240 else { return }
            let start = StateVector(position: a.position, velocity: v.departure)
            guard OrbitalElements(state: start, mu: mu).periapsis > floor || (1..<16).allSatisfy({ Kepler.propagate(start, mu: mu, seconds: flight * Double($0) / 16).position.length > floor }) else { return }
            best = Solution(plan: VoyagePlan(kind: .rendezvous, bodies: [s.body, s.body], times: [now + wait, end], radii: [s.radius], station: id), departureBurn: d1, arrivalBurn: d2)
        }
        for i in 0..<60 { for j in 0..<44 { tryOne(150 + turn * 2.2 * Double(i) / 59, turn * (0.12 + 0.83 * Double(j) / 43)) } }
        for step in [0.02, 0.006, 0.002] {
            guard let c = best?.plan else { return nil }
            let w = c.departure - now, f = c.duration
            for i in -4...4 { for j in -4...4 { tryOne(w + Double(i) * step / 3 * turn, f + Double(j) * step / 3 * turn) } }
        }
        return best
    }
}
