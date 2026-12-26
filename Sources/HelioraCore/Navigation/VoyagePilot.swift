import Foundation
import simd

/// Flies a voyage. Everything here follows from the state, so a replay repeats it to the last bit.
extension Simulation {
    // MARK: Commands

    func applyVoyage(_ command: ShipCommand) -> CommandOutcome {
        switch command {
        case .fly(let plan, let skipWait): return begin(plan, skipWait: skipWait)
        case .rendezvous(let id):
            guard let why = voyageProblem() else {
                let s = id.station
                guard ship.reference == s.body else { return .refused("Fly to \(s.body.name) first. \(s.name) orbits there.") }
                guard let found = Rendezvous.plan(from: ship.local, at: time, to: id, burnRate: performance.acceleration(propellant: ship.propellant)) else { return .refused("There is no safe way to \(s.name) from this orbit.") }
                docking = DockingState(station: id)
                start(found.plan)
                voyage!.nextEvent = found.plan.departure + -specification.burnTime(forDeltaV: found.departureBurn, from: ship.propellant) / 2
                voyage!.isReady = true
                return .applied
            }
            return .refused(why)
        case .cancelVoyage:
            guard voyage != nil else { return .refused("There is no voyage to cancel.") }
            endVoyage(.voyageAborted)
        case .skipCoast: return skipCoast()
        default: break
        }
        return .applied
    }

    /// Why a voyage cannot start now, or nil when it can.
    public func voyageProblem() -> String? {
        if voyage != nil { return "A voyage is already under way." }
        if transfer != nil || isBurningNode { return "The autopilot has the drive." }
        if isDocked { return "Undock first." }
        if surface.isLanded || surface.assist != nil { return "Climb to orbit first." }
        if ship.propellant <= 0 { return "The tanks are empty. Refuel on Ship Engineering." }
        if performance.maxThrust <= specification.maxThrust * 0.1 || systems.thermal.state == .shutdown { return "The drive is out of action. See Ship Engineering." }
        return nil
    }

    private func begin(_ plan: VoyagePlan, skipWait: Bool) -> CommandOutcome {
        if let why = voyageProblem() { return .refused(why) }
        guard plan.isValid, plan.kind != .rendezvous else { return .refused("That flight plan is not complete.") }
        guard let leg = plan.leg(0), let budget = plan.budget(), plan.legs.count == plan.bodies.count - 1 else { return .refused("No free-fall path joins those dates.") }
        guard budget.total * 1.15 + 1 < deltaVRemaining else { return .refused("This trip needs \(Readout.speed(budget.total)), more than the tanks hold.") }
        for (r, id) in zip(plan.radii.dropLast(), plan.bodies.dropFirst()) where r < Catalog.body(id).radius * 1.01 { return .refused("The pass at \(id.name) is too low.") }
        let body = Catalog.body(plan.origin), ceiling = body.radius + (GroundModel.of(plan.origin)?.ceiling ?? 0) + 30
        if skipWait {
            // The clock moves to the last turn before departure, on a round orbit that lines up with the way out.
            let now = OrbitalElements(state: ship.local, mu: body.mu), keep = ship.reference == plan.origin && now.isBound && now.eccentricity < 0.05 && now.periapsis > ceiling && now.semiMajorAxis < body.radius * 8
            let r = keep ? now.semiMajorAxis : max(VoyagePlan.parkingRadius(plan.origin), ceiling), out = leg.excessOut.normalizedOrZero
            let north = keep ? ship.local.position.cross(ship.local.velocity).normalizedOrZero : Vec3(0, 0, 1)
            var normal = (north - out * north.dot(out)).normalizedOrZero
            if normal.length < 0.5 { normal = out.anyPerpendicular }
            let period = 2 * .pi * sqrt(r * r * r / body.mu), e = 1 + r * leg.excessOut.lengthSquared / body.mu, turn = acos(-1 / e), before = 0.6
            let burn = simd_quatd(angle: -turn, axis: normal).act(out), here = simd_quatd(angle: -before * 2 * .pi, axis: normal).act(burn)
            setClock(max(time, plan.departure + -before * period))
            ship = ShipState(local: StateVector(position: here * r, velocity: normal.cross(here) * sqrt(body.mu / r)), reference: plan.origin, attitude: .looking(along: normal.cross(here), up: here), propellant: ship.propellant, radiatorTemperature: ship.radiatorTemperature)
            surface = SurfaceState(); liftOutput = .zero
            clearContacts()
        } else {
            guard ship.reference == plan.origin else { return .refused("This trip starts at \(plan.origin.name). The ship is at \(ship.reference.name).") }
            let now = orbit
            guard now.isBound, now.periapsis > ceiling, now.apoapsis < Ephemeris.sphereOfInfluence[Catalog.position(of: plan.origin)] * 0.5 else { return .refused("Fly to a closed orbit around \(plan.origin.name) first.") }
            guard plan.departure - time > -2 * Astro.day else { return .refused("That departure date has passed.") }
        }
        start(plan)
        voyage!.wanted = leg.excessOut
        voyage!.nextEvent = max(time, plan.departure + -0.62 * orbit.period)
        return .applied
    }

    private func start(_ new: VoyagePlan) {
        plan(nil)
        isPaused = false; hold = .stabilize; ship.throttle = 0
        if systems.rules.hasSystems, systems.thermal.command < 1 { autopilot(.radiators(1)) }
        setTarget(new.destination)
        voyage = Voyage(plan: new, at: time)
        emit(.voyageStarted(new.destination))
    }

    func endVoyage(_ event: SimulationEvent) {
        guard let v = voyage else { return }
        voyage = nil
        ship.throttle = 0; hold = .stabilize
        if case .voyageComplete = event { let o = orbit; lastVoyage = VoyageReport(voyage: v, arrival: time, periapsis: o.periapsis, apoapsis: o.apoapsis) }
        emit(event)
    }

    /// Flies on to the next thing the flight computer has to do. The physics are the same, only the waiting is gone.
    private func skipCoast() -> CommandOutcome {
        guard let v = voyage else { return .refused("There is no voyage to skip ahead on.") }
        guard !v.isBurning else { return .refused("The drive is burning. Skipping works while the ship coasts.") }
        isPaused = false
        let period = orbit.period
        if v.phase == .waiting, !v.isReady, v.nextEvent - time > 3 * period {
            // Many turns on a parking orbit: the plain conic carries the ship over them.
            let gap = ((v.nextEvent - time) / period - 1).rounded(.down) * period
            // A bulge turns the orbit slowly on the way.
            ship.local = perturbations.oblateness ? carried(ship.local, seconds: gap) : Kepler.propagate(ship.local, mu: Catalog.body(ship.reference).mu, seconds: gap)
            setClock(time + gap)
        }
        let leg = v.leg, phase = v.phase, step = v.approachStep, count = v.corrections.count, ready = v.isReady
        for _ in 0..<400 {
            guard let now = voyage, now.leg == leg, now.phase == phase, now.approachStep == step, now.corrections.count == count, now.correction == nil, now.isReady == ready else { break }
            let left = now.nextEvent - time
            advance(by: max(0.01, left > 200 ? left - 100 : min(left, 20)))
        }
        requestedWarp = 1
        return .applied
    }

    // MARK: Guidance

    private func acceleration() -> Double { max(performance.acceleration(propellant: ship.propellant), 1e-9) }
    private func burnTime(_ dv: Double) -> Double { specification.burnTime(forDeltaV: dv, from: ship.propellant) / max(0.05, performance.maxThrust / specification.maxThrust) }

    /// The change of velocity that is still to come, for a burn that follows the ship's place.
    func voyageDemand(_ v: Voyage) -> Vec3? {
        if let c = v.correction { return c }
        let body = Catalog.body(ship.reference)
        switch v.phase {
        case .departure where v.plan.kind == .rendezvous:
            guard let id = v.plan.station else { return nil }
            let end = id.station.approachPoint(Rendezvous.holdDistance, at: v.plan.arrival)
            return Kepler.lambert(from: ship.local.position, to: end.position, seconds: max(30, v.plan.arrival - time), mu: body.mu, normal: ship.local.position.cross(ship.local.velocity)).map { $0.departure - ship.local.velocity }
        case .departure, .flyby: return Kepler.escapeVelocity(at: ship.local.position, excess: v.wanted, mu: body.mu) - ship.local.velocity
        case .capture where v.plan.kind == .rendezvous: return brakingDemand(v)
        case .capture:
            // A fast arrival starts to brake before the planet's own pull takes over, so everything is measured from the planet.
            let s = shipState - ephemeris[v.to], r = s.position, h = r.cross(s.velocity).normalizedOrZero
            // A small body turns the path little, so a ship that comes in low lifts itself back as it slows down.
            let round = sqrt(Catalog.body(v.to).mu / r.length), low = v.plan.radii[v.leg] * 0.92 - r.length
            return h.cross(r.normalizedOrZero) * round + r.normalizedOrZero * (0.35 * round * (low / (v.plan.radii[v.leg] * 0.15)).clamped(0, 1)) - s.velocity
        default: return nil
        }
    }

    /// The demand as the drive follows it. A burn that lasts a good part of a turn would dip into the air on its way around, so its downward part waits until the ship is climbing.
    func voyageThrust(_ v: Voyage) -> Vec3? {
        guard let want = voyageDemand(v) else { return nil }
        guard v.phase == .departure, v.plan.kind != .rendezvous, v.correction == nil else { return want }
        return Simulation.climbing(want, from: ship.local, around: Catalog.body(ship.reference), acceleration: acceleration())
    }

    /// The way to point on a departure. While the orbit is still closed and the burn is long for it, the ship pushes ahead and spirals up. After that it steers straight for the way out.
    static func climbing(_ want: Vec3, from s: StateVector, around body: Body, acceleration a: Double) -> Vec3 {
        let r = s.position.length, turn = 2 * .pi * sqrt(r * r * r / body.mu), up = s.position / r
        let energy = s.velocity.lengthSquared / 2 - body.mu / r
        if want.length / a > turn * 0.16, energy < 0 || r < body.radius * 1.6 { return s.velocity.normalizedOrZero * want.length }
        let sink = want.dot(up)
        return sink < 0 && r < body.radius * 1.6 && s.velocity.dot(up) < 0.02 * s.velocity.length ? want - up * sink : want
    }

    /// Flies a departure burn ahead of time and gives the speed it takes, or nil when it does not work out.
    private func rehearse(from start: StateVector, wanted: Vec3) -> (spent: Double, seconds: Double)? {
        let body = Catalog.body(ship.reference), a0 = acceleration(), flow = performance.massFlow / (specification.dryMass + ship.propellant), low = body.radius * 1.003 + (GroundModel.of(ship.reference)?.ceiling ?? 0)
        var s = start, t = 0.0, spent = 0.0
        for _ in 0..<6000 {
            let r = s.position.length, want = Kepler.escapeVelocity(at: s.position, excess: wanted, mu: body.mu) - s.velocity
            if want.length < 0.004 { return (spent, t) }
            guard r > low, t < 4e6 else { return nil }
            let a = a0 / max(0.35, 1 - flow * t), h = min(max(4, 0.012 * sqrt(r * r * r / body.mu)), want.length / a), push = Simulation.climbing(want, from: s, around: body, acceleration: a).normalizedOrZero * a
            func pull(_ p: Vec3) -> Vec3 { p * (-body.mu / pow(p.lengthSquared, 1.5)) + push }
            // A midpoint step is enough for a choice between start times.
            let v1 = s.velocity + pull(s.position) * (h / 2), p1 = s.position + s.velocity * (h / 2)
            s = StateVector(position: s.position + v1 * h, velocity: s.velocity + pull(p1) * h)
            spent += a * h; t += h
        }
        return nil
    }

    /// The most throttle a fast arrival may use, so it stops at the planet and not short of it.
    func voyageThrottle(_ v: Voyage) -> Double {
        guard v.phase == .capture, v.plan.kind != .rendezvous else { return 1 }
        let s = shipState - ephemeris[v.to], speed = s.velocity.length, ahead = -s.position.dot(s.velocity) / max(speed, 1e-9), round = sqrt(Catalog.body(v.to).mu / v.plan.radii[v.leg])
        guard speed > 3 * round, ahead > v.plan.radii[v.leg] * 0.5 else { return 1 }
        return ((speed * speed - 4 * round * round) / (2 * ahead) / acceleration()).clamped(0.02, 1)
    }
    /// Time before the arrival date at which a fast arrival has to brake, when that is outside the planet's sphere.
    private func earlyBrake(_ v: Voyage) -> Double? {
        guard v.isLastLeg, v.plan.kind != .rendezvous, let leg = v.plan.leg(v.leg) else { return nil }
        let speed = leg.excessIn.length, lead = burnTime(speed) / 2 * 1.06, sphere = Ephemeris.sphereOfInfluence[Catalog.position(of: v.to)]
        return lead * speed > sphere * 0.8 ? lead : nil
    }

    /// Brings the ship to rest beside a station: only ever slows down, and removes any drift to the side.
    private func brakingDemand(_ v: Voyage) -> Vec3? {
        guard let id = v.plan.station else { return nil }
        let hold = id.station.approachPoint(Rendezvous.holdDistance, at: time), gap = hold.position - ship.local.position, rate = ship.local.velocity - hold.velocity
        let way = gap.normalizedOrZero, speed = rate.dot(way), allowed = sqrt(2 * 0.7 * acceleration() * gap.length)
        return way * min(0, allowed - speed) - (rate - way * speed)
    }

    /// Where the nose should point during a voyage. Nil leaves it to the attitude hold.
    func voyageHeading() -> Vec3? {
        guard let v = voyage else { return nil }
        if let d = voyageThrust(v) {
            if v.phase == .capture, v.plan.kind == .rendezvous, d.length < 0.002, let id = v.plan.station { return (id.station.approachPoint(Rendezvous.holdDistance, at: time).velocity - ship.local.velocity).normalizedOrZero }
            return d.length > 1e-9 ? d.normalizedOrZero : nil
        }
        // Turn early, so the drive lights on time.
        guard v.isReady, v.nextEvent - time < 90 else { return nil }
        switch v.phase {
        case .waiting:
            var next = v
            next.phase = .departure
            guard v.plan.kind != .rendezvous else { return voyageDemand(next)?.normalizedOrZero }
            let there = Kepler.propagate(ship.local, mu: Catalog.body(ship.reference).mu, seconds: max(0, v.nextEvent - time))
            return (Kepler.escapeVelocity(at: there.position, excess: v.wanted, mu: Catalog.body(ship.reference).mu) - there.velocity).normalizedOrZero
        case .cruise where v.plan.kind != .rendezvous: return (ephemeris[v.to].velocity - shipState.velocity).normalizedOrZero
        case .approach where v.approachStep >= 3:
            let mu = Catalog.body(ship.reference).mu, there = Kepler.propagate(ship.local, mu: mu, seconds: max(0, v.nextEvent - time))
            guard v.isLastLeg else { return (Kepler.escapeVelocity(at: there.position, excess: v.wanted, mu: mu) - there.velocity).normalizedOrZero }
            let h = there.position.cross(there.velocity).normalizedOrZero
            return (h.cross(there.position.normalizedOrZero) * sqrt(mu / there.position.length) - there.velocity).normalizedOrZero
        case .cruise where v.plan.kind == .rendezvous:
            return brakingDemand(v).flatMap { $0.length > 0.001 ? $0.normalizedOrZero : (v.plan.station!.station.local(at: time).velocity - ship.local.velocity).normalizedOrZero }
        default: return nil
        }
    }

    /// The offset at a planet that sets up its pass or its capture.
    private func aim(_ v: Voyage, incoming: Vec3) -> Vec3 {
        let mu = Catalog.body(v.to).mu
        guard !v.isLastLeg, let next = v.plan.leg(v.leg + 1) else {
            return CourseCorrection.offset(speed: incoming.length, incoming: incoming, side: incoming.cross(Vec3(0, 0, 1)), periapsis: v.plan.radii[v.leg], mu: mu)
        }
        let pass = FlybyEstimate(body: v.to, incoming: incoming, outgoing: next.excessOut)
        return CourseCorrection.offset(speed: incoming.length, incoming: incoming, side: incoming.normalizedOrZero - next.excessOut.normalizedOrZero, periapsis: pass.periapsis, mu: mu)
    }

    private func planCorrections(_ v: inout Voyage) {
        let from = v.phase == .departure || v.phase == .flyby ? ship.reference : v.from, end = v.plan.times[v.leg + 1], total = end - time
        guard v.plan.kind != .rendezvous else { v.corrections = [time + total * 0.35, time + total * 0.7]; v.nextEvent = v.corrections[0]; return }
        guard let leg = v.plan.leg(v.leg) else { return }
        let out = Ephemeris.sphereOfInfluence[Catalog.position(of: from)] * 3 / max(leg.excessOut.length, 0.5), into = Ephemeris.sphereOfInfluence[Catalog.position(of: v.to)] * 4 / max(leg.excessIn.length, 0.5)
        let first = min(out, 0.12 * total), last = total - max(min(into, 0.12 * total), (earlyBrake(v) ?? 0) * 1.1 + (earlyBrake(v) == nil ? 0 : 20_000))
        v.corrections = [first, total * 0.35, total * 0.75, last].filter { $0 >= first && $0 <= last }.map { time + $0 }
        v.nextEvent = v.corrections[0]
    }

    /// Looks at where the voyage is and says how long the next step may be. Nil when there is no voyage.
    func guideVoyage() -> Double? {
        guard var v = voyage else { return nil }
        let phase = v.phase
        defer { if voyage != nil { voyage = v; if v.phase != phase { emit(.voyagePhase(v.phase)) } } }
        let sky = ephemeris
        func fall() -> Double { NBody.naturalStep(FreeBody(local: ship.local, reference: ship.reference), in: sky) }
        func until(_ t: SimulationTime) -> Double {
            let left = t - time
            return left > 90 && v.isReady ? min(fall(), left - 90) : min(fall(), max(left, 0.001), v.isReady ? 0.5 : .infinity)
        }
        if let c = v.correction {
            guard c.length > 1e-7, ship.propellant > 0 else { v.correction = nil; return 0.5 }
            return 0.5
        }
        switch v.phase {
        case .waiting:
            if time < v.nextEvent, v.nextEvent - time > 0.01 { return until(v.nextEvent) }
            guard v.isReady else {
                // The best place on the next turn is the one where the velocity is nearest to what the way out needs.
                let mu = Catalog.body(ship.reference).mu, turn = orbit.period
                var best = (cost: Double.infinity, at: 0.0)
                func look(_ t: Double) {
                    let s = Kepler.propagate(ship.local, mu: mu, seconds: t), c = (Kepler.escapeVelocity(at: s.position, excess: v.wanted, mu: mu) - s.velocity).length
                    if c < best.cost { best = (c, t) }
                }
                for k in 0...240 { look(200 + turn * Double(k) / 240) }
                if v.plan.kind != .rendezvous, let leg = v.plan.leg(0) {
                    let at = time + best.at, point = Kepler.propagate(ship.local, mu: mu, seconds: best.at).position
                    v.wanted = CourseCorrection.refine(leg.excessOut, leaving: ship.reference, from: point, at: at, arrival: v.plan.times[1], target: v.to, offset: aim(v, incoming: leg.excessIn), field: shipField)
                }
                let centre = best.at
                best.cost = .infinity
                for k in -40...40 { look(centre + turn / 240 * Double(k) / 10) }
                var ignition = best.at - burnTime(best.cost) / 2
                if ignition < 100 { ignition += turn }
                if burnTime(best.cost) > turn * 0.12 {
                    // Long burns are rehearsed from places all around the orbit.
                    var least = Double.infinity
                    func attempt(_ t: Double) {
                        guard t >= 100, let r = rehearse(from: Kepler.propagate(ship.local, mu: mu, seconds: t), wanted: v.wanted), r.spent < least else { return }
                        least = r.spent; ignition = t
                    }
                    for k in 0..<36 { attempt(110 + turn * Double(k) / 36) }
                    let middle = ignition
                    for k in -4...4 where k != 0 { attempt(middle + turn / 36 * Double(k) / 5) }
                }
                v.nextEvent = time + ignition
                v.isReady = true
                return until(v.nextEvent)
            }
            v.phase = .departure; v.isReady = false; v.departureBurn = v.spent
            return 0.5
        case .departure, .flyby:
            guard let left = voyageDemand(v) else { endVoyage(.voyageAborted); return 0.5 }
            let done = left.length < 5e-5 || left.length < 0.02 && ship.forward.dot(left) < 0.3 * left.length
            guard done else { return 0.5 }
            if v.phase == .departure {
                v.departureBurn = v.spent - v.departureBurn
                v.departureExcess = OrbitReport.excess(ship.local, mu: Catalog.body(ship.reference).mu, outbound: true)
            } else {
                v.passes[v.passes.count - 1].burn = v.spent - v.passes[v.passes.count - 1].burn
                v.passes[v.passes.count - 1].outgoing = OrbitReport.excess(ship.local, mu: Catalog.body(ship.reference).mu, outbound: true)
                v.leg += 1
            }
            planCorrections(&v)
            v.phase = .cruise; v.isReady = false; v.approachStep = 0
            return 0.5
        case .cruise where v.plan.kind == .rendezvous:
            guard let id = v.plan.station else { endVoyage(.voyageAborted); return 0.5 }
            if let next = v.corrections.first {
                if next - time > 0.01 { return min(fall(), next - time) }
                v.corrections.removeFirst()
                v.nextEvent = v.corrections.first ?? v.plan.arrival
                let mu = Catalog.body(ship.reference).mu, end = id.station.approachPoint(Rendezvous.holdDistance, at: v.plan.arrival), a = ship.local.position
                let angle = acos((a.normalizedOrZero.dot(end.position.normalizedOrZero)).clamped(-1, 1)).degrees
                if angle < 165, let way = Kepler.lambert(from: a, to: end.position, seconds: v.plan.arrival - time, mu: mu, normal: a.cross(ship.local.velocity)) {
                    let dv = way.departure - ship.local.velocity
                    if dv.length > 1e-6, dv.length < 0.3 { v.correction = dv }
                }
                return 0.5
            }
            // Braking starts when the distance left is what it takes to stop, with time to turn around first.
            let hold = id.station.approachPoint(Rendezvous.holdDistance, at: time), gap = hold.position - ship.local.position, rate = ship.local.velocity - hold.velocity, speed = max(rate.length, 1e-6)
            let stop = speed * speed / (2 * 0.8 * acceleration()), left = (gap.length - stop) / speed
            v.isReady = true
            v.nextEvent = time + max(0, min(left, v.plan.arrival - time + 30))
            if left < 0.5 || time > v.plan.arrival + 30 { v.phase = .capture; return 0.25 }
            return left > 180 ? min(fall(), (left - 90) * 0.5) : 0.5
        case .cruise:
            if ship.reference == v.to { v.phase = .approach; v.approachStep = 0; v.nextEvent = time; noteEntry(&v); return 0.5 }
            if time > v.plan.times[v.leg + 1] + 5 * Astro.day { endVoyage(.voyageAborted); return 0.5 }
            guard let next = v.corrections.first else {
                v.nextEvent = v.plan.times[v.leg + 1]
                guard let lead = earlyBrake(v) else { return max(0.01, fall()) }
                let s = shipState - sky[v.to], left = -s.position.dot(s.velocity) / s.velocity.lengthSquared - lead
                v.nextEvent = time + max(0, left)
                if left < 0.5 { v.phase = .capture; return 0.5 }
                v.isReady = left < 7200
                return until(v.nextEvent)
            }
            if next - time > 0.01 { return min(fall(), next - time) }
            v.corrections.removeFirst()
            v.nextEvent = v.corrections.first ?? v.plan.times[v.leg + 1]
            if ship.reference == .sol, let leg = v.plan.leg(v.leg), let found = CourseCorrection.solve(FreeBody(local: ship.local, reference: .sol), at: time, arrival: v.plan.times[v.leg + 1], target: v.to, offset: aim(v, incoming: leg.excessIn), field: shipField), found.change.length > 1e-6 {
                v.correction = found.change
            }
            return 0.5
        case .approach:
            guard ship.reference == v.to else { return fall() }
            let mu = Catalog.body(v.to).mu, r = ship.local.position.length
            if v.approachStep >= 3 {
                if v.nextEvent - time > 0.01 { return until(v.nextEvent) }
                v.phase = v.isLastLeg ? .capture : .flyby; v.isReady = false
                if !v.isLastLeg { v.passes[v.passes.count - 1].burn = v.spent }
                return 0.5
            }
            if v.nextEvent - time > 0.01 { return min(fall(), v.nextEvent - time) }
            let incoming = OrbitReport.excess(ship.local, mu: mu, outbound: false)
            var low = v.plan.radii[v.leg], side = incoming.cross(Vec3(0, 0, 1))
            if !v.isLastLeg {
                // The way on is worked out again from the date of the pass as it now stands.
                let pass = time + max(0, OrbitalElements(state: ship.local, mu: mu).timeToPeriapsis)
                let next = VoyageLeg(from: v.to, to: v.plan.bodies[v.leg + 2], departure: pass, arrival: v.plan.times[v.leg + 2]) ?? v.plan.leg(v.leg + 1)!
                var after = v
                after.leg += 1
                v.wanted = next.excessOut
                for _ in 0..<2 {
                    low = FlybyEstimate(body: v.to, incoming: incoming, outgoing: v.wanted).periapsis; side = incoming.normalizedOrZero - v.wanted.normalizedOrZero
                    v.wanted = CourseCorrection.refine(next.excessOut, leaving: v.to, from: side.normalizedOrZero * low, at: pass, arrival: v.plan.times[v.leg + 2], target: after.to, offset: aim(after, incoming: next.excessIn), field: shipField)
                }
                // A turn that gravity cannot give in full is flown as far as it goes. The rest is a correction later on.
                v.wanted = FlybyEstimate.within(v.wanted, after: incoming, at: v.to)
                low = FlybyEstimate(body: v.to, incoming: incoming, outgoing: v.wanted).periapsis; side = incoming.normalizedOrZero - v.wanted.normalizedOrZero
            }
            // Same speed, turned so the lowest point and the plane come out right.
            let up = ship.local.position / r, v2 = ship.local.velocity.lengthSquared, fast = sqrt(max(0, v2 + 2 * mu / low - 2 * mu / r)), across = min(low * fast / r, sqrt(v2) * 0.9999)
            let axis = side.cross(incoming), flat = (axis - up * axis.dot(up)).normalizedOrZero
            let want = up * -sqrt(max(0, v2 - across * across)) + flat.cross(up) * across, dv = want - ship.local.velocity
            let el = OrbitalElements(state: StateVector(position: ship.local.position, velocity: want), mu: mu), left = el.timeToPeriapsis
            let after = v.isLastLeg ? fast - sqrt(mu / low) : 0
            let burn = v.isLastLeg ? burnTime(max(0, after)) : burnTime((Kepler.escapeVelocity(at: el.basis.p * low, excess: v.wanted, mu: mu) - el.basis.q * fast).length)
            let ignition = left - burn / 2
            if dv.length > 2e-6, dv.length < 3, ignition > 60 { v.correction = dv }
            v.approachStep = ignition > 2400 ? v.approachStep + 1 : 3
            if v.approachStep == 3 { v.nextEvent = time + max(0, ignition); v.isReady = true } else { v.nextEvent = time + ignition * (v.approachStep == 1 ? 0.5 : 0.7) }
            return 0.5
        case .capture:
            guard let left = voyageDemand(v) else { return 0.5 }
            if v.plan.kind == .rendezvous {
                let hold = v.plan.station!.station.approachPoint(Rendezvous.holdDistance, at: time), rate = (ship.local.velocity - hold.velocity).length
                guard rate < 0.003 || ship.propellant <= 0 else { return 0.25 }
            } else { guard ship.reference == v.to && left.length < 1e-4 && ship.local.position.length > v.plan.radii[v.leg] * 0.912 || ship.propellant <= 0 else { return 0.5 } }
            let end = v.to, station = v.plan.station
            voyage = v
            endVoyage(.voyageComplete(end))
            autopilot(.throttle(0)); autopilot(.warp(1))
            if station != nil { autopilot(.dock(true)) }
            return 0.25
        }
    }

    private func noteEntry(_ v: inout Voyage) {
        guard !v.isLastLeg else { return }
        let into = OrbitReport.excess(ship.local, mu: Catalog.body(v.to).mu, outbound: false)
        v.passes.append(Voyage.Pass(body: v.to, closest: ship.local.position.length, time: time, incoming: into, outgoing: into, sunBefore: shipState.velocity, sunAfter: shipState.velocity, burn: 0))
    }

    /// Keeps the figures of the pass while the ship is inside the planet's sphere.
    func trackPass() {
        guard var v = voyage, var p = v.passes.last, ship.reference == p.body else { return }
        let r = ship.local.position.length
        if r < p.closest { p.closest = r; p.time = time }
        p.sunAfter = shipState.velocity
        v.passes[v.passes.count - 1] = p
        voyage = v
    }

    /// Highest warp for the voyage. It slows ahead of every event, so none is run over in one frame.
    func voyageWarp(frame: Double) -> Double {
        guard let v = voyage else { return .infinity }
        if v.isBurning { return 50 }
        let left = v.nextEvent - time
        return max(left < 95 && v.isReady ? 10 : 50, min(left - (v.isReady ? 90 : 0), left * 0.25 + 20) / frame)
    }
}

extension OrbitReport {
    /// Velocity far from the body on the way in or out. On a closed orbit it is zero.
    public static func excess(_ s: StateVector, mu: Double, outbound: Bool) -> Vec3 {
        let el = OrbitalElements(state: s, mu: mu), v2 = s.velocity.lengthSquared - 2 * mu / s.position.length
        guard v2 > 0, el.eccentricity > 1 else { return .zero }
        let (p, q) = el.basis, a = el.asymptote
        return (outbound ? p * cos(a) + q * sin(a) : p * -cos(a) + q * sin(a)) * sqrt(v2)
    }
}
