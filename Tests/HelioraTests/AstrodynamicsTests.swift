import XCTest
import simd
@testable import HelioraCore

/// Version 1.4.0: flight plans, and the flights that follow them.
final class AstrodynamicsTests: XCTestCase {
    /// Flies a voyage to its end with the pilot's own command to skip the quiet parts.
    static func finish(_ sim: Simulation, visit: ((Simulation) -> Void)? = nil) {
        for _ in 0..<6000 where sim.voyage != nil {
            if !sim.issue(.skipCoast).isApplied { sim.advance(by: 20) }
            visit?(sim)
        }
    }

    // MARK: Lambert and porkchop

    func testLambertAgreesWithVallado() throws {
        // Example 7-5 in Vallado, Fundamentals of Astrodynamics and Applications.
        let v = try XCTUnwrap(Kepler.lambert(from: Vec3(15945.34, 0, 0), to: Vec3(12214.83399, 10249.46731, 0), seconds: 76 * 60, mu: 398_600.4418))
        XCTAssertEqual(v.departure.x, 2.058925, accuracy: 2e-5); XCTAssertEqual(v.departure.y, 2.915956, accuracy: 2e-5)
        XCTAssertEqual(v.arrival.x, -3.451569, accuracy: 2e-5); XCTAssertEqual(v.arrival.y, 0.910301, accuracy: 2e-5)
    }
    func testLegsEndAtTheirPlanet() throws {
        for (b, days) in [(BodyID.venus, 140.0), (.mars, 230), (.jupiter, 900), (.saturn, 2100)] {
            let t = SimulationTime.campaignStart, leg = try XCTUnwrap(VoyageLeg(from: .earth, to: b, departure: t, arrival: t + days * Astro.day))
            XCTAssertLessThan((leg.state(at: leg.arrival).position - Ephemeris.state(of: b, at: leg.arrival).position).length, 50, "\(b)")
            XCTAssertLessThan((leg.state(at: leg.arrival).velocity - leg.end).length, 1e-5)
        }
    }
    func testPorkchopCellsAreTheTripsTheyName() throws {
        let chart = Porkchop.window(from: .earth, to: .mars, after: .campaignStart, columns: 40, rows: 36), best = try XCTUnwrap(chart.best)
        let lowest = try XCTUnwrap(chart[best.column, best.row])
        XCTAssertTrue(chart.cells.compactMap { $0 }.allSatisfy { $0.total >= lowest.total })
        XCTAssert((5...25).contains(lowest.c3), "\(lowest.c3)")
        for (i, j) in [(3, 8), (20, 18), (33, 30), (best.column, best.row)] {
            guard let cell = chart[i, j] else { continue }
            let plan = try XCTUnwrap(chart.plan(x: Double(i) / 39, y: Double(j) / 35)), b = try XCTUnwrap(plan.budget())
            XCTAssertEqual(b.total, cell.total, accuracy: 1e-6); XCTAssertEqual(b.c3, cell.c3, accuracy: 1e-6)
            let place = chart.place(of: plan)
            XCTAssertEqual(place.x, Double(i) / 39, accuracy: 1e-9); XCTAssertEqual(place.y, Double(j) / 35, accuracy: 1e-9)
        }
        // The window is as cheap as the planner's own best trip.
        let best2 = try XCTUnwrap(TransferPlanner.bestBallistic(from: .earth, to: .mars, after: .campaignStart))
        XCTAssertLessThan(lowest.departureBurn, best2.departureDeltaV * 1.25)
    }

    /// Every place on the plot must give a flight that follows its own Lambert arc and ends in orbit.
    func testAnyPorkchopPointFliesItsLambertTransfer() throws {
        var flown = 0
        for (a, b) in [(BodyID.earth, BodyID.mars), (.earth, .venus), (.earth, .jupiter), (.mars, .earth), (.earth, .ceres), (.earth, .mercury)] {
            let chart = Porkchop.window(from: a, to: b, after: .campaignStart, columns: 48, rows: 48)
            for (x, y) in [(0.5, 0.5), (0.1, 0.25), (0.35, 0.8), (0.8, 0.35), (0.95, 0.9)] {
                guard let plan = chart.plan(x: x, y: y) else { continue }
                let leg = try XCTUnwrap(plan.leg(0)), cost = try XCTUnwrap(plan.budget()).total, sim = Simulation(), name = "\(a) \(b) \(x) \(y)"
                XCTAssertEqual(sim.issue(.fly(plan, skipWait: true)), .applied, name)
                var worst = 0.0
                AstrodynamicsTests.finish(sim) { s in
                    guard s.voyage?.phase == .cruise, s.ship.reference == .sol else { return }
                    let wanted = leg.state(at: s.time).position
                    worst = max(worst, (s.shipState.position - wanted).length / wanted.length)
                }
                let r = try XCTUnwrap(sim.lastVoyage, name)
                XCTAssertLessThan(worst, 0.035, "\(name) left its arc")
                XCTAssertLessThan((r.voyage.departureExcess - leg.excessOut).length, max(0.35, leg.excessOut.length * 0.06), name)
                XCTAssertLessThan(abs(r.arrival - plan.arrival), 1.5 * Astro.day + plan.duration * 0.01, name)
                XCTAssertEqual(sim.ship.reference, b, name)
                XCTAssertGreaterThan(r.periapsis, plan.radii[0] * 0.8, name); XCTAssertLessThan(r.apoapsis, plan.radii[0] * 1.6, name)
                XCTAssertLessThan(r.voyage.spent, cost * 1.35 + 0.5, name)
                XCTAssertLessThan(r.voyage.trimmed, 0.3 + cost * 0.04, name)
                flown += 1
            }
        }
        XCTAssertGreaterThan(flown, 24)
    }
    func testVoyageCanWaitInItsOwnOrbit() throws {
        let sim = Simulation(), chart = Porkchop.window(from: .earth, to: .mars, after: sim.time), found = try XCTUnwrap(chart.bestPlan)
        let plan = VoyagePlan(from: .earth, to: .mars, departure: sim.time + 0.4 * Astro.day, arrival: sim.time + 0.4 * Astro.day + found.duration)
        XCTAssertEqual(sim.issue(.fly(plan, skipWait: false)), .applied)
        // The computer has the ship until the pilot cancels.
        for c in [ShipCommand.throttle(0.5), .hold(.prograde), .transfer(.mars), .executeNode, .plan(ManeuverNode(time: sim.time + 100, prograde: 1)), .jump(sim.time + 1e7), .land(nil), .fly(plan, skipWait: true)] {
            guard case .refused(let why) = sim.issue(c) else { XCTFail("\(c) ran"); continue }
            XCTAssertTrue(why.hasSuffix("."), why)
        }
        AstrodynamicsTests.finish(sim)
        XCTAssertEqual(sim.lastVoyage?.voyage.plan, plan)
        XCTAssertEqual(sim.ship.reference, .mars)

        let other = Simulation()
        XCTAssertEqual(other.issue(.fly(plan, skipWait: false)), .applied)
        XCTAssertEqual(other.issue(.cancelVoyage), .applied)
        XCTAssertNil(other.voyage); XCTAssertEqual(other.issue(.throttle(0.5)), .applied)
    }
    func testBadPlansAreRefused() {
        let t = SimulationTime.campaignStart, sim = Simulation()
        for plan in [VoyagePlan(from: .earth, to: .mars, departure: t + 100, arrival: t + 50), VoyagePlan(from: .earth, to: .halley, departure: t, arrival: t + 1e8), VoyagePlan(from: .earth, to: .earth, departure: t, arrival: t + 1e7),
                     VoyagePlan(from: .earth, to: .mars, departure: SimulationTime(seconds: .nan), arrival: t), VoyagePlan(kind: .assist, bodies: [.earth, .venus, .mars], times: [t, t + 1e7, t + 3e7], radii: [100, 10_000])] {
            XCTAssertNotEqual(sim.issue(.fly(plan, skipWait: true)), .applied)
            XCTAssertNil(sim.voyage)
        }
        let far = VoyagePlan(from: .mars, to: .earth, departure: t + 1e7, arrival: t + 3e7)
        XCTAssertNotEqual(sim.issue(.fly(far, skipWait: false)), .applied, "The ship is at Earth")
    }

    // MARK: Gravity assist

    func testFlybyFigures() {
        // A symmetric pass turns by twice the arcsine of one over the eccentricity.
        let mu = Catalog.body(.venus).mu, rp = 9000.0, v = 6.0, e = 1 + rp * v * v / mu, turn = 2 * asin(1 / e)
        let into = Vec3(v, 0, 0), out = Vec3(v * cos(turn), v * sin(turn), 0), pass = FlybyEstimate(body: .venus, incoming: into, outgoing: out)
        XCTAssertEqual(pass.periapsis, rp, accuracy: 0.5); XCTAssertEqual(pass.turn, turn, accuracy: 1e-9); XCTAssertEqual(pass.burn, 0, accuracy: 1e-9)
        XCTAssertTrue(pass.isFeasible); XCTAssertEqual(pass.gain, 2 * v * sin(turn / 2), accuracy: 1e-6)
        XCTAssertFalse(FlybyEstimate(body: .mars, incoming: Vec3(20, 0, 0), outgoing: Vec3(-20, 0, 0)).isFeasible)
        // The aim point gives that pass when flown.
        let b = CourseCorrection.offset(speed: v, incoming: into, side: into - out, periapsis: rp, mu: mu), start = StateVector(position: into.normalizedOrZero * -2e7 + b, velocity: into * sqrt(1 + 2 * mu / 2e7 / (v * v)))
        XCTAssertEqual(OrbitalElements(state: start, mu: mu).periapsis, rp, accuracy: rp * 0.01)
    }
    func testAssistsArePlannedAndFlown() throws {
        for route in GravityAssist.routes {
            let sim = Simulation(), s = try XCTUnwrap(GravityAssist.best(route, after: sim.time), route.title), legs = s.plan.legs
            XCTAssertTrue(s.plan.isValid && s.flyby.isFeasible && s.directTotal != nil, route.title)
            XCTAssertGreaterThan(s.flyby.periapsis, VoyagePlan.lowestPass(route.bodies[1])); XCTAssertGreaterThan(s.flyby.gain, 1)
            XCTAssertEqual(legs.count, 2)
            XCTAssertEqual(sim.issue(.fly(s.plan, skipWait: true)), .applied)
            AstrodynamicsTests.finish(sim)
            let r = try XCTUnwrap(sim.lastVoyage, route.title), pass = try XCTUnwrap(r.voyage.passes.first)
            XCTAssertEqual(r.voyage.passes.count, 1); XCTAssertEqual(pass.body, route.bodies[1]); XCTAssertEqual(sim.ship.reference, route.bodies[2])
            XCTAssertGreaterThan(pass.closest, VoyagePlan.lowestPass(pass.body) * 0.995, route.title)
            XCTAssertEqual(pass.closest / s.flyby.periapsis, 1, accuracy: 0.12, route.title)
            XCTAssertEqual(pass.turn.degrees, s.flyby.turn.degrees, accuracy: 2, route.title)
            XCTAssertLessThan(pass.burn, 0.6, route.title)
            // The planet, and not the drive, changed the speed around the Sun.
            XCTAssertGreaterThan((pass.sunAfter - pass.sunBefore).length, pass.burn * 3 + 0.5, route.title)
            XCTAssertLessThan(abs(r.arrival - s.plan.arrival), 12 * Astro.day, route.title)
            XCTAssertLessThan(r.apoapsis, s.plan.radii[1] * 1.3, route.title)
        }
    }
    func testAssistSavesPropellantInFlight() throws {
        let route = GravityAssist.Route([.earth, .venus, .mercury], years: 4), s = try XCTUnwrap(GravityAssist.best(route, after: .campaignStart)), direct = try XCTUnwrap(s.direct)
        XCTAssertGreaterThan(try XCTUnwrap(s.saving), 1)
        let one = Simulation(), two = Simulation()
        one.issue(.fly(s.plan, skipWait: true)); two.issue(.fly(direct, skipWait: true))
        AstrodynamicsTests.finish(one); AstrodynamicsTests.finish(two)
        XCTAssertLessThan(try XCTUnwrap(one.lastVoyage).voyage.spent + 1, try XCTUnwrap(two.lastVoyage).voyage.spent)
        XCTAssertGreaterThan(one.ship.propellant, two.ship.propellant)
    }

    // MARK: Hohmann and torch

    func testHohmannAgainstTorch() throws {
        let ship = ShipSpecification(), c = try XCTUnwrap(TripComparison(from: .earth, to: .mars, after: .campaignStart, ship: ship, propellant: ship.propellantCapacity))
        XCTAssertEqual(c.ideal.total, 5.59, accuracy: 0.05); XCTAssertEqual(c.ideal.timeOfFlight / Astro.day, 258.9, accuracy: 1.5)
        XCTAssertLessThan(c.hohmann.total, 9); XCTAssertGreaterThan(c.torch.total, c.hohmann.total * 20)
        XCTAssertLessThan(c.torch.time, c.hohmann.time / 20); XCTAssertGreaterThan(c.torch.peakSpeed, c.hohmann.peakSpeed * 3)
        XCTAssertLessThan(c.hohmann.massFraction, 0.01); XCTAssertGreaterThan(c.torch.massFraction, c.hohmann.massFraction * 10); XCTAssertLessThan(c.torch.massFraction, 2.0 / 3)
        XCTAssertEqual(c.hohmann.massFraction, 1 - exp(-c.hohmann.total / ship.exhaustVelocity), accuracy: 1e-9)
        XCTAssertGreaterThan(c.timeSaved, 0)
        // Speed up to the flip and down again: twice the flip speed over the whole trip.
        XCTAssertEqual(c.torchAcceleration * Astro.standardGravity * c.torch.time, c.flipSpeed * 2, accuracy: c.flipSpeed * 0.05); XCTAssertLessThan(c.torchAcceleration, ship.acceleration(propellant: ship.propellantCapacity) / Astro.standardGravity)
        let slow = Simulation()
        XCTAssertEqual(slow.issue(.fly(c.hohmannPlan, skipWait: true)), .applied)
        AstrodynamicsTests.finish(slow)
        XCTAssertEqual(slow.lastVoyage?.voyage.plan.kind, .hohmann)
        XCTAssertEqual(try XCTUnwrap(slow.lastVoyage).voyage.spent, c.hohmann.total, accuracy: c.hohmann.total * 0.15)
        let fast = Simulation()
        XCTAssertEqual(fast.issue(.transfer(.mars)), .applied)
        for _ in 0..<4000 where fast.transfer != nil { fast.advance(by: 600) }
        XCTAssertEqual(fast.ship.reference, .mars)
        XCTAssertEqual(fast.time - .campaignStart, c.torch.time, accuracy: c.torch.time * 0.15)
        XCTAssertEqual(ShipSpecification().deltaV(propellant: 640_000) - fast.deltaVRemaining, c.torch.total, accuracy: c.torch.total * 0.2)
    }

    // MARK: Orbit and ground track

    func testOrbitReport() {
        let body = Catalog.body(.earth), el = OrbitalElements(semiMajorAxis: 12_000, eccentricity: 0.3, inclination: 0.7, ascendingNode: 1.1, argumentOfPeriapsis: 2.0, trueAnomaly: 0.9, mu: body.mu), s = el.state, r = OrbitReport(local: s, around: .earth)
        XCTAssertEqual(r.elements.semiMajorAxis, 12_000, accuracy: 1e-6); XCTAssertEqual(r.elements.eccentricity, 0.3, accuracy: 1e-12)
        XCTAssertEqual(r.elements.inclination, 0.7, accuracy: 1e-12); XCTAssertEqual(r.elements.ascendingNode, 1.1, accuracy: 1e-12); XCTAssertEqual(r.elements.argumentOfPeriapsis, 2, accuracy: 1e-11); XCTAssertEqual(r.elements.trueAnomaly, 0.9, accuracy: 1e-11)
        XCTAssertEqual(r.periapsisAltitude, 8400 - body.radius, accuracy: 1e-6); XCTAssertEqual(r.apoapsisAltitude, 15_600 - body.radius, accuracy: 1e-6)
        XCTAssertEqual(r.energy, -body.mu / 24_000, accuracy: 1e-9); XCTAssertEqual(r.momentum.length, sqrt(body.mu * 12_000 * 0.91), accuracy: 1e-6)
        XCTAssertEqual(r.eccentricity.length, 0.3, accuracy: 1e-12); XCTAssertEqual(r.eccentricity.normalizedOrZero.dot(el.basis.p), 1, accuracy: 1e-12)
        XCTAssertEqual(r.elements.period, 2 * .pi * sqrt(pow(12_000, 3) / body.mu), accuracy: 1e-6)
        XCTAssertEqual(OrbitReport(local: StateVector(position: Vec3(7000, 0, 0), velocity: Vec3(0, 12, 0)), around: .earth).apoapsisAltitude, .infinity)
    }
    func testGroundTrack() throws {
        let sim = Simulation(), body = Catalog.body(.earth), report = OrbitReport(local: sim.ship.local, around: .earth), tilt = min(report.equatorialInclination.degrees, 180 - report.equatorialInclination.degrees)
        let track = GroundTrack.trace(sim.ship.local, around: .earth, at: sim.time, turns: 3, before: 0)
        XCTAssertEqual(track[0].time, sim.time); XCTAssertEqual(track.map { abs($0.latitude) }.max()!, tilt, accuracy: 0.3)
        XCTAssertEqual(track[0].altitude, 412, accuracy: 0.5)
        // One turn later the Earth has turned underneath, so the track lies further west.
        let turn = track.first { $0.time.seconds >= sim.time.seconds + report.elements.period - 1 }!, shift = (turn.longitude - track[0].longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        XCTAssertEqual(shift, -report.elements.period / Astro.day * body.spin, accuracy: 0.3)
        // The track agrees with a real flight.
        sim.advance(by: 1200)
        let here = GroundTrack.point(sim.ship.local.position, over: body, at: sim.time), told = track.min { abs($0.time - sim.time) < abs($1.time - sim.time) }!
        XCTAssertEqual(here.latitude, told.latitude, accuracy: 1.2)
        let strips = GroundTrack.strips(track)
        XCTAssertGreaterThan(strips.count, 2); XCTAssertEqual(strips.reduce(0) { $0 + $1.count }, track.count)
        XCTAssertTrue(strips.allSatisfy { s in zip(s, s.dropFirst()).allSatisfy { abs($0.longitude - $1.longitude) < 180 } })
    }

    // MARK: Node handles

    func testHandlesChangeTheirOwnPart() {
        let n = ManeuverNode(time: .campaignStart + 1000, prograde: 0.1, normal: 0.2, radial: 0.3)
        XCTAssertEqual(NodeHandle.prograde.pull(n, by: 0.05).prograde, 0.15, accuracy: 1e-12); XCTAssertEqual(NodeHandle.retrograde.pull(n, by: 0.05).prograde, 0.05, accuracy: 1e-12)
        XCTAssertEqual(NodeHandle.normal.pull(n, by: 0.05).normal, 0.25, accuracy: 1e-12); XCTAssertEqual(NodeHandle.antinormal.pull(n, by: 0.05).normal, 0.15, accuracy: 1e-12)
        XCTAssertEqual(NodeHandle.radialOut.pull(n, by: 0.05).radial, 0.35, accuracy: 1e-12); XCTAssertEqual(NodeHandle.radialIn.pull(n, by: 0.05).radial, 0.25, accuracy: 1e-12)
        XCTAssertEqual(NodeHandle.time.pull(n, by: 60).time - n.time, 60, accuracy: 1e-6)
        // Each arrow points the way its burn pushes.
        let s = Simulation().ship.local
        for h in NodeHandle.arrows {
            let empty = ManeuverNode(time: .campaignStart), pushed = h.pull(empty, by: 1).vector(in: s)
            XCTAssertEqual(pushed.dot(h.direction(in: s)), 1, accuracy: 1e-12, h.title)
        }
    }
    func testForecastIsWhatTheBurnGives() throws {
        let sim = Simulation(), n = ManeuverNode(time: sim.time + 1500, prograde: 0.6, normal: 0.1), f = sim.forecast(n)
        XCTAssertGreaterThan(f.path.count, 100); XCTAssertEqual(f.budgetLeft, sim.deltaVRemaining - n.deltaV, accuracy: 1e-9); XCTAssertNil(f.encounter); XCTAssertFalse(f.hits)
        XCTAssertEqual(f.ignition + f.burnTime / 2 - n.time, 0, accuracy: 1e-3)
        XCTAssertEqual(f.path.map(\.length).max()!, f.after.elements.apoapsis, accuracy: 60)
        sim.issue(.plan(n)); XCTAssertEqual(sim.issue(.executeNode), .applied)
        for _ in 0..<400 where sim.node != nil { sim.advance(by: 10) }
        XCTAssertNil(sim.node)
        XCTAssertEqual(sim.orbit.apoapsis, f.after.elements.apoapsis, accuracy: 60); XCTAssertEqual(sim.orbit.inclination, f.after.elements.inclination, accuracy: 0.003)
        // A burn without speed would never end.
        sim.issue(.plan(ManeuverNode(time: sim.time + 500)))
        XCTAssertNotEqual(sim.issue(.executeNode), .applied)
        // Straight down meets the ground.
        XCTAssertTrue(sim.forecast(ManeuverNode(time: sim.time + 500, prograde: -4)).hits)
    }

    // MARK: Stations

    func testStationsKeepTheirOrbits() {
        XCTAssertEqual(StationID.allCases.map(\.name), ["Meridian Orbital Dock", "Selene Gateway", "Ares Spire", "Phobos Tether Anchor", "Ceres Belt Station", "Europa Iceport", "Titan Skyhook"]); XCTAssertEqual(StationID.allCases.map(\.station.body), [.earth, .moon, .mars, .mars, .ceres, .europa, .titan])
        for id in StationID.allCases {
            let s = id.station, t = SimulationTime.campaignStart, a = s.local(at: t), mu = Catalog.body(s.body).mu
            XCTAssertEqual(OrbitalElements(state: a, mu: mu).eccentricity, 0, accuracy: 1e-9)
            XCTAssertGreaterThan(s.altitude, (GroundModel.of(s.body)?.ceiling ?? 0) + 30)
            let b = s.local(at: t + 1000), k = Kepler.propagate(a, mu: mu, seconds: 1000)
            XCTAssertLessThan((b.position - k.position).length, 0.001)
            XCTAssertEqual(s.attitude(at: t).act(Vec3(1, 0, 0)).dot(a.velocity.normalizedOrZero), 1, accuracy: 1e-9); XCTAssertEqual(s.attitude(at: t).act(Vec3(0, 0, 1)).dot(a.position.normalizedOrZero), 1, accuracy: 1e-9)
            // The berth moves as the station's own frame says.
            let step = (s.berth(at: t + 1).position - s.berth(at: t).position), v = s.berth(at: t).velocity
            XCTAssertLessThan((step - v - (s.berth(at: t + 1).velocity - v) / 2).length, 1e-4)
        }
    }
    func testDockingAtEveryStation() throws {
        for id in StationID.allCases {
            let sim = Simulation()
            XCTAssertEqual(sim.issue(.placeAtStation(id, distance: 0.6)), .applied)
            let far = try XCTUnwrap(sim.dockingReadings); XCTAssertEqual(far.range, 0.6, accuracy: 1e-6); XCTAssertEqual(far.angle, 0, accuracy: 1e-4); XCTAssertEqual(far.closing, 0, accuracy: 1e-6)
            XCTAssertEqual(sim.issue(.dock(true)), .applied)
            var seen: [DockingPhase] = [], fastest = 0.0
            for _ in 0..<4000 where sim.docking?.phase != .hard {
                if sim.docking?.phase == .approach, let r = sim.dockingReadings, r.range < 0.0006 { fastest = max(fastest, r.closing) }
                sim.advance(by: 0.1)
                if let p = sim.docking?.phase, seen.last != p { seen.append(p) }
            }
            XCTAssertEqual(seen, [.approach, .soft, .hard], id.name); XCTAssertLessThan(fastest, DockingLimits.closing)
            let events = sim.drainEvents(); XCTAssertTrue(events.contains(.softCapture(id))); XCTAssertTrue(events.contains(.docked(id)))
            // It stays on the port through many turns at high warp.
            sim.advance(by: 40_000)
            let r = try XCTUnwrap(sim.dockingReadings); XCTAssertLessThan(r.range, 1e-6); XCTAssertLessThan(r.angle, 0.001); XCTAssertTrue(sim.isDocked)
            for c in [ShipCommand.throttle(1), .transfer(.jupiter), .hold(.prograde), .launchProbe(.ahead, speed: 0.01), .placeAtStation(id, distance: 1), .station(nil)] { XCTAssertNotEqual(sim.issue(c), .applied, "\(c)") }
            XCTAssertEqual(sim.issue(.undock), .applied); XCTAssertFalse(sim.isDocked)
            for _ in 0..<600 { sim.advance(by: 0.1) }
            let out = try XCTUnwrap(sim.dockingReadings); XCTAssertEqual(out.range, 0.018, accuracy: 0.008); XCTAssertFalse(sim.isDocked); XCTAssertLessThan(out.closing, 0)
            XCTAssertEqual(sim.issue(.throttle(0.1)), .applied)
        }
    }
    func testAPilotCanDockByHand() throws {
        let sim = Simulation()
        sim.issue(.placeAtStation(.meridianDock, distance: 0.05)); sim.issue(.hold(.free))
        let spin = StationID.meridianDock.station.turnRate
        sim.ship.angularVelocity = sim.ship.attitude.inverse.act(spin)
        for _ in 0..<6000 where !sim.isDocked {
            // Taps on the thrusters, as a pilot gives them.
            let r = sim.dockingReadings!, wanted = min(0.0006, r.axial * 0.05 + 0.0002)
            var push = Vec3.zero
            push.x = ((wanted - r.closing) * 4000).clamped(-1, 1)
            // The ship faces the station, so its left is the station's right.
            push.y = ((r.lateral.x * 0.05 + r.drift.x) * 4000).clamped(-1, 1); push.z = (-(r.lateral.y * 0.05 + r.drift.y) * 4000).clamped(-1, 1)
            sim.input.translation = push
            sim.step(realSeconds: 0.05)
        }
        XCTAssertTrue(sim.isDocked)
    }
    func testHardContactBouncesOff() throws {
        let sim = Simulation()
        sim.issue(.placeAtStation(.aresSpire, distance: 0.06)); sim.issue(.hold(.free))
        let s = StationID.aresSpire.station
        sim.ship.angularVelocity = sim.ship.attitude.inverse.act(s.turnRate)
        sim.ship.local.velocity -= s.attitude(at: sim.time).act(Vec3(0.004, 0, 0))
        for _ in 0..<400 { sim.advance(by: 0.1) }
        XCTAssertFalse(sim.isDocked); XCTAssertGreaterThan(sim.dockingReadings!.axial, 0)
        XCTAssertTrue(sim.drainEvents().contains { if case .stationContact(let v) = $0 { return abs(v - 4) < 0.5 }; return false })
        sim.issue(.placeAtStation(.aresSpire, distance: 0.06))
        // A crooked ship is not latched.
        sim.issue(.hold(.free)); sim.ship.attitude = (sim.ship.attitude * simd_quatd(angle: 0.3, axis: Vec3(0, 0, 1))).normalized; sim.ship.local.velocity -= s.attitude(at: sim.time).act(Vec3(0.0002, 0, 0))
        for _ in 0..<4000 { sim.advance(by: 0.1) }
        XCTAssertFalse(sim.isDocked)
    }
    func testRendezvousThenDock() throws {
        for id in StationID.allCases {
            let sim = Simulation()
            if id != .meridianDock { sim.issue(.place(id.station.body, altitude: id.station.altitude * 0.8)) }
            XCTAssertEqual(sim.issue(.rendezvous(id)), .applied, id.name)
            AstrodynamicsTests.finish(sim)
            XCTAssertEqual(try XCTUnwrap(sim.dockingReadings).range, Rendezvous.holdDistance, accuracy: id.station.body == .ceres ? 25.0 : 4.5, id.name)
            XCTAssertEqual(sim.docking?.isGuided, true)
            for _ in 0..<3000 where !sim.isDocked { sim.advance(by: 0.5) }
            XCTAssertTrue(sim.isDocked, id.name)
        }
        XCTAssertNotEqual(Simulation().issue(.rendezvous(.aresSpire)), .applied)
    }

    // MARK: Probes

    func testProbesFlyOnTheirOwn() throws {
        let sim = Simulation()
        for aim in ProbeAim.directions { XCTAssertEqual(sim.issue(.launchProbe(aim, speed: 0.05)), .applied, aim.title) }
        let fleet = try XCTUnwrap(sim.fleet); XCTAssertEqual(fleet.probes.count, 7); XCTAssertEqual(fleet.selected, 7)
        for p in fleet.probes { XCTAssertEqual(p.separation.length, 0.05, accuracy: 1e-9) }
        let f = ManeuverNode.frame(sim.ship.local)
        XCTAssertEqual(fleet.probes[1].separation.dot(f.prograde), 0.05, accuracy: 1e-9); XCTAssertEqual(fleet.probes[6].separation.dot(f.radial), -0.05, accuracy: 1e-9)
        // The same fall as an independent two-body answer, while the ship thrusts away.
        let start = fleet.probes[1].free.local
        sim.issue(.hold(.normal)); sim.issue(.throttle(0.2))
        for _ in 0..<60 { sim.advance(by: 10) }
        let p = try XCTUnwrap(sim.fleet).probes[1], told = Kepler.propagate(start, mu: Catalog.body(.earth).mu, seconds: 600)
        XCTAssertLessThan((p.free.local.position - told.position).length, 0.2); XCTAssertGreaterThan((p.free.local.position - sim.ship.local.position).length, 10)
        XCTAssertGreaterThan(p.data, 1000); XCTAssertGreaterThan(sim.telemetry(of: p).dataRate, 1)
        XCTAssertEqual(sim.issue(.launchProbe(.ahead, speed: 1)), .applied); XCTAssertNotEqual(sim.issue(.launchProbe(.ahead, speed: 1)), .applied, "Eight is the limit")
        XCTAssertEqual(sim.issue(.selectProbe(3)), .applied); XCTAssertEqual(sim.fleet?.selected, 3); XCTAssertEqual(sim.issue(.removeProbe(3)), .applied); XCTAssertNotEqual(sim.issue(.selectProbe(3)), .applied)
        XCTAssertNotEqual(sim.issue(.launchProbe(.ahead, speed: 9)), .applied); XCTAssertNotEqual(sim.issue(.launchProbe(.ahead, speed: .nan)), .applied)
    }
    func testProbeFlybyOfTheMoon() throws {
        let sim = Simulation(), window = try XCTUnwrap(sim.probeWindow(to: .moon))
        for _ in 0..<100 { sim.advance(by: window.wait / 100) }
        XCTAssertEqual(sim.issue(.launchProbe(.flyby(.moon), speed: 0)), .applied)
        let sent = try XCTUnwrap(sim.fleet).probes[0]
        XCTAssertLessThanOrEqual(sent.separation.length, Probe.kick)
        for _ in 0..<900 where sim.fleet!.probes[0].passes.last?.body != .moon || sim.fleet!.probes[0].free.reference == .moon { sim.advance(by: 1000) }
        let p = sim.fleet!.probes[0], pass = try XCTUnwrap(p.passes.last { $0.body == .moon })
        XCTAssertTrue(p.isActive); XCTAssertGreaterThan(pass.altitude, 50); XCTAssertLessThan(pass.altitude, 3000); XCTAssertGreaterThan(pass.data, 1000)
        XCTAssertNotEqual(sim.issue(.launchProbe(.flyby(.neptune), speed: 0)), .applied); XCTAssertNotEqual(sim.issue(.launchProbe(.flyby(.sol), speed: 0)), .applied)
    }
    func testProbeThatHitsTheGroundIsLost() throws {
        let sim = Simulation()
        sim.issue(.launchProbe(.retrograde, speed: 1))
        sim.advance(by: 4000)
        XCTAssertEqual(sim.fleet?.probes[0].impact, .earth); XCTAssertTrue(sim.drainEvents().contains(.probeLost(1)))
    }

    // MARK: Replay

    /// One recorded flight with everything in it.
    static func grandTour() -> (Simulation, FlightRecording) {
        let sim = Simulation()
        sim.startRecording()
        func fly(_ frames: Int, _ dt: Double = 1 / 60.0) { for i in 0..<frames { sim.step(realSeconds: dt * (1 + 0.2 * sin(Double(i)))) } }
        sim.issue(.launchProbe(.prograde, speed: 0.05)); fly(20)
        sim.issue(.plan(ManeuverNode(time: sim.time + 300, prograde: 0.02))); sim.issue(.executeNode); sim.issue(.warp(50)); fly(500)
        sim.issue(.placeAtStation(.meridianDock, distance: 0.08)); sim.issue(.dock(true)); sim.issue(.warp(5))
        for _ in 0..<3000 where sim.docking?.phase != .hard { fly(1) }
        sim.issue(.warp(1000)); fly(30); sim.issue(.undock); fly(200)
        sim.issue(.warp(1_000_000))
        if let s = GravityAssist.best(.init([.earth, .venus, .mars], years: 6.4), after: sim.time) { sim.issue(.fly(s.plan, skipWait: true)) }
        for k in 0..<6000 where sim.voyage != nil { if k % 3 == 0 { sim.issue(.skipCoast) }; sim.issue(.warp(1_000_000)); fly(4) }
        sim.issue(.launchProbe(.flyby(.phobos), speed: 0)); fly(20)
        return (sim, sim.stopRecording()!)
    }
    func testGrandTourReplaysIdentically() throws {
        let (sim, r) = AstrodynamicsTests.grandTour()
        XCTAssertEqual(sim.ship.reference, .mars); XCTAssertEqual(sim.lastVoyage?.voyage.passes.count, 1)
        XCTAssertTrue(r.verify())
        let copy = try JSONDecoder().decode(FlightRecording.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(copy, r); XCTAssertTrue(copy.verify()); XCTAssertEqual(copy.replay().snapshot.digest, sim.snapshot.digest)
    }
    func testSavesInTheMiddleCarryOn() throws {
        // A save during a voyage, a docking and with probes out goes on exactly as the flight does.
        for case_ in 0..<3 {
            let sim = Simulation()
            switch case_ {
            case 0: sim.issue(.fly(Porkchop.window(from: .earth, to: .mars, after: sim.time).bestPlan!, skipWait: true)); sim.issue(.skipCoast); sim.issue(.skipCoast); sim.advance(by: 100)
            case 1: sim.issue(.placeAtStation(.aresSpire, distance: 0.05)); sim.issue(.dock(true)); for _ in 0..<1200 where !sim.isDocked { sim.advance(by: 0.1) }; sim.advance(by: 2)
            default: sim.issue(.launchProbe(.normal, speed: 0.3)); sim.advance(by: 5000)
            }
            let shot = try JSONDecoder().decode(SimulationSnapshot.self, from: JSONEncoder().encode(sim.snapshot)), other = Simulation(snapshot: shot)
            for _ in 0..<50 { sim.advance(by: 7); other.advance(by: 7) }
            XCTAssertEqual(sim.snapshot.digest, other.snapshot.digest, "case \(case_)")
            let save = try JSONDecoder().decode(SavedFlight.self, from: JSONEncoder().encode(sim.saved)), third = Simulation()
            third.restore(save)
            XCTAssertEqual(third.voyage, sim.voyage); XCTAssertEqual(third.docking, sim.docking); XCTAssertEqual(third.fleet, sim.fleet)
        }
    }
    func testUnusedFeaturesLeaveNoTrace() throws {
        let sim = Simulation(), text = String(decoding: try JSONEncoder().encode(sim.snapshot), as: UTF8.self) + String(decoding: try JSONEncoder().encode(sim.saved), as: UTF8.self)
        for word in ["voyage", "docking", "fleet"] { XCTAssertFalse(text.contains(word), word) }
    }
}
