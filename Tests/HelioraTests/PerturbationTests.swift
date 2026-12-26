import simd
@testable import HelioraCore
import XCTest

/// The bulge of the planets and the push of sunlight, checked against textbook theory and against flights without them.
final class PerturbationTests: XCTestCase {
    private let day = 86_400.0
    private let earth = Catalog.body(.earth)

    /// Mean turn of the node and the periapsis in degrees per day over a flight, from least squares through one reading for each turn.
    private func measured(_ start: StateVector, around id: BodyID, days: Double, _ p: Perturbations, from t0: SimulationTime = .campaignStart) -> (node: Double, apsis: Double, states: [StateVector]) {
        let period = OrbitalElements(state: start, mu: Catalog.body(id).mu).period, turns = Int(days * day / period)
        var b = FreeBody(local: start, reference: id), t = t0, rows: [(Double, Double, Double)] = [], states: [StateVector] = []
        var last: (Double, Double)?
        for _ in 0...turns {
            let el = OrbitDrift.equatorial(b.local, around: Catalog.body(id))
            func near(_ x: Double, _ y: Double?) -> Double { y.map { $0 + (x - $0 + .pi).truncatingRemainder(dividingBy: 2 * .pi) - .pi + ((x - $0 + .pi).truncatingRemainder(dividingBy: 2 * .pi) < 0 ? 2 * .pi : 0) } ?? x }
            let n = near(el.ascendingNode, last?.0), w = near(el.argumentOfPeriapsis, last?.1)
            last = (n, w); rows.append((t - t0, n, w)); states.append(b.local)
            b = NBody.fly(b, from: t, to: t + period, perturbed: p, craft: p.ship); t = t + period
        }
        func slope(_ y: (((Double, Double, Double)) -> Double)) -> Double {
            let n = Double(rows.count), mx = rows.reduce(0) { $0 + $1.0 } / n, my = rows.reduce(0) { $0 + y($1) } / n
            return rows.reduce(0) { $0 + ($1.0 - mx) * (y($1) - my) } / rows.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }
        }
        return (slope { $0.1 }.degrees * day, slope { $0.2 }.degrees * day, states)
    }

    // MARK: The bulge

    func testPublishedFigures() throws {
        XCTAssertEqual(try XCTUnwrap(Oblateness.of(.earth)).j2, 1.0826e-3, accuracy: 1e-6); XCTAssertEqual(try XCTUnwrap(Oblateness.of(.mars)).j2, 1.9555e-3, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(Oblateness.of(.jupiter)).j2, 0.014697, accuracy: 1e-6); XCTAssertEqual(try XCTUnwrap(Oblateness.of(.saturn)).j2, 0.016291, accuracy: 1e-6)
        XCTAssertNil(Oblateness.of(.phobos)); XCTAssertEqual(Oblateness.acceleration(at: Vec3(20, 0, 0), around: .phobos), .zero)
    }
    func testBulgeFollowsEachBodysRealPole() throws {
        for (id, tilt) in [(BodyID.earth, 23.44), (.mars, 25.19), (.jupiter, 3.13), (.saturn, 26.73), (.uranus, 97.77), (.neptune, 28.32)] {
            let b = Catalog.body(id), s = Ephemeris.state(of: id, at: SimulationTime(seconds: 0)), normal = s.position.cross(s.velocity).normalizedOrZero, f = try XCTUnwrap(Oblateness.of(id))
            // Look for the direction with the strongest outward push. It has to be the real pole, leaning by the tilt in every textbook.
            var best = (push: -Double.infinity, way: Vec3.zero)
            for k in 0..<20_000 { let z = 1 - 2 * (Double(k) + 0.5) / 20_000, a = Double(k) * 2.399_963_229_728_653, w = (1 - z * z).squareRoot(), way = Vec3(cos(a) * w, sin(a) * w, z), push = Oblateness.acceleration(at: way * b.radius * 1.5, around: id).dot(way); if push > best.push { best = (push, way) } }
            let lean = acos(best.way.dot(normal).clamped(-1, 1)).degrees
            XCTAssertEqual(min(abs(lean - tilt), abs(180 - lean - tilt)), 0, accuracy: 1.3, id.name)
            // Neptune's axis nods by half a degree under Triton's pull, so its lean depends on the date.
            XCTAssertEqual(acos(b.pole.dot(normal)).degrees, tilt, accuracy: id == .neptune ? 0.6 : 0.35, id.name)
            // Twice as strong over the poles as over the equator, and the other way.
            let r = f.radius * 1.2, k = 1.5 * f.j2 * b.mu * f.radius * f.radius / pow(r, 4), side = b.pole.anyPerpendicular
            XCTAssertEqual(Oblateness.acceleration(at: b.pole * r, around: id).dot(b.pole) / k, 2, accuracy: 1e-9); XCTAssertEqual(Oblateness.acceleration(at: side * r, around: id).dot(side) / k, -1, accuracy: 1e-9)
        }
    }
    func testPullIsTheSlopeOfThePotential() throws {
        for id in [BodyID.earth, .saturn, .uranus, .vesta] {
            let f = try XCTUnwrap(Oblateness.of(id)), p = Vec3(0.7, -0.4, 0.55).normalizedOrZero * f.radius * 1.7, h = f.radius * 1e-4
            let slope = Vec3((Oblateness.potential(f, at: p + Vec3(h, 0, 0)) - Oblateness.potential(f, at: p - Vec3(h, 0, 0))) / (2 * h), (Oblateness.potential(f, at: p + Vec3(0, h, 0)) - Oblateness.potential(f, at: p - Vec3(0, h, 0))) / (2 * h), (Oblateness.potential(f, at: p + Vec3(0, 0, h)) - Oblateness.potential(f, at: p - Vec3(0, 0, h))) / (2 * h)), a = Oblateness.pull(f, at: p)
            XCTAssertEqual((a + slope).length / a.length, 0, accuracy: 1e-6, id.name)
        }
    }

    // MARK: Orbits that use it

    func testSunSynchronousOrbitKeepsUpWithTheSun() throws {
        XCTAssertEqual(DriftOrbit.sunRate(.earth), 0.9856, accuracy: 0.0001)
        for altitude in [700.0, 720, 800] {
            let i = try XCTUnwrap(DriftOrbit.sunSynchronousInclination(around: .earth, a: earth.radius + altitude))
            XCTAssertGreaterThan(i, 98.1); XCTAssertLessThan(i, 98.65)
        }
        let t0 = SimulationTime.campaignStart, s = try XCTUnwrap(DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: t0))
        let theory = try XCTUnwrap(OrbitDrift(s, around: .earth))
        XCTAssertEqual(theory.nodePerDay, 0.9856, accuracy: 0.0002)
        XCTAssertEqual(DriftOrbit.solarTime(node: theory.elements.ascendingNode, around: .earth, at: t0), 10.5, accuracy: 1e-6)
        // Thirty days, about 435 turns, in the full field with the Moon and the Sun.
        let flown = measured(s, around: .earth, days: 30, .standard)
        XCTAssertEqual(flown.node, theory.nodePerDay, accuracy: theory.nodePerDay * 0.005, "flown \(flown.node) against \(theory.nodePerDay)")
        print("SSO 30 d: flown \(flown.node), theory \(theory.nodePerDay) deg/day")
        // The solar time at the node moves only by the equation of time.
        let end = try XCTUnwrap(OrbitDrift(try XCTUnwrap(flown.states.last), around: .earth)), hours = DriftOrbit.solarTime(node: end.elements.ascendingNode, around: .earth, at: t0 + Double(flown.states.count - 1) * OrbitalElements(state: s, mu: earth.mu).period)
        XCTAssertEqual(hours, 10.5, accuracy: 0.35)
        // A round Earth does not turn the plane.
        XCTAssertLessThan(abs(measured(s, around: .earth, days: 5, .none).node), 0.01)
    }
    func testMolniyaHoldsItsHighPointInTheNorth() throws {
        XCTAssertEqual(OrbitDrift.criticalInclination, 63.4349, accuracy: 0.0001)
        let t0 = SimulationTime.campaignStart, s = DriftOrbit.molniya(over: 90, at: t0), d = try XCTUnwrap(OrbitDrift(s, around: .earth)), el = d.elements
        XCTAssertEqual(el.period, earth.dayLength / 2, accuracy: 0.5); XCTAssertEqual(el.eccentricity, 0.74, accuracy: 0.002); XCTAssertEqual(el.inclination.degrees, 63.435, accuracy: 0.01)
        XCTAssertEqual(d.apsisPerDay, 0, accuracy: 0.0005)
        let tilted = DriftOrbit.molniya(over: 90, at: t0, inclination: 45), other = try XCTUnwrap(OrbitDrift(tilted, around: .earth))
        // The bulge alone: no Moon and no Sun, which have a small say on so high an orbit.
        func alone(_ s: StateVector) -> Double {
            var x = s, t = 0.0; let ref = Catalog.position(of: .earth), field = ForceField(.standard, Perturbations.meridian)!, end = 30 * day
            func a(_ p: Vec3) -> Vec3 { let r = p.length; return p * (-earth.mu / (r * r * r)) + Oblateness.pull(Oblateness.table[ref]!, at: p) }
            _ = field
            while t < end {
                let r = x.position.length, h = min(end - t, 0.02 * (r * r * r / earth.mu).squareRoot())
                let k1 = a(x.position), v1 = x.velocity, k2 = a(x.position + v1 * (h / 2)), v2 = x.velocity + k1 * (h / 2), k3 = a(x.position + v2 * (h / 2)), v3 = x.velocity + k2 * (h / 2), k4 = a(x.position + v3 * h), v4 = x.velocity + k3 * h
                x.position += (v1 + v2 * 2 + v3 * 2 + v4) * (h / 6); x.velocity += (k1 + k2 * 2 + k3 * 2 + k4) * (h / 6); t += h
            }
            let turn = (OrbitDrift.equatorial(x, around: earth).argumentOfPeriapsis - OrbitDrift.equatorial(s, around: earth).argumentOfPeriapsis).wrappedAngle
            return (turn > .pi ? turn - 2 * .pi : turn).degrees / 30
        }
        XCTAssertEqual(alone(s), 0, accuracy: 0.003); XCTAssertEqual(alone(tilted), other.apsisPerDay, accuracy: 0.02 * abs(other.apsisPerDay)); XCTAssertGreaterThan(other.apsisPerDay, 0.2)
        // The full field, as the ship flies it.
        let still = measured(s, around: .earth, days: 30, .standard), turning = measured(tilted, around: .earth, days: 30, .standard)
        print("Molniya 30 d: flown \(still.apsis), at 45 deg \(turning.apsis) against \(other.apsisPerDay) deg/day")
        XCTAssertLessThan(abs(still.apsis), 0.02); XCTAssertGreaterThan(turning.apsis, 0.2)
        // It spends most of each turn far north, and its apogees stand over the same two longitudes.
        XCTAssertGreaterThan(DriftOrbit.dwell(s, around: .earth, north: 45), 0.65)
        let marks = GroundTrack.trace(s, around: .earth, at: t0, turns: 2, samplesPerTurn: 720).max { $0.altitude < $1.altitude }
        XCTAssertEqual(try XCTUnwrap(marks).latitude, 63.4, accuracy: 0.6)
    }
    func testRatesAroundOtherPlanets() throws {
        for (id, altitude) in [(BodyID.mars, 400.0), (.jupiter, 30_000), (.saturn, 40_000), (.uranus, 9000)] {
            let b = Catalog.body(id), s = OrbitDrift.state(OrbitalElements(semiMajorAxis: (b.radius + altitude) / 0.7, eccentricity: 0.3, inclination: 0.8, ascendingNode: 1, argumentOfPeriapsis: 2, trueAnomaly: 0.3, mu: b.mu), around: b), d = try XCTUnwrap(OrbitDrift(s, around: id))
            let flown = measured(s, around: id, days: 12, .standard)
            // First-order theory leaves out terms of the size of J2 itself.
            XCTAssertEqual(flown.node / d.nodePerDay, 1, accuracy: 0.05, id.name); XCTAssertEqual(flown.apsis / d.apsisPerDay, 1, accuracy: 0.08, id.name)
        }
    }
    func testCarryAgreesWithTheFlight() throws {
        let t0 = SimulationTime.campaignStart, s = try XCTUnwrap(DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: t0)), span = 5 * day
        let flown = NBody.fly(FreeBody(local: s, reference: .earth), from: t0, to: t0 + span, perturbed: .standard, craft: Perturbations.meridian).local, carried = try XCTUnwrap(OrbitDrift(s, around: .earth)).carry(s, seconds: span), kepler = Kepler.propagate(s, mu: earth.mu, seconds: span)
        XCTAssertLessThan((flown.position - carried.position).length, 0.2 * (flown.position - kepler.position).length)
        XCTAssertLessThan((flown.position - carried.position).length, 150)
    }

    // MARK: Sunlight

    func testPressureFallsWithTheSquareOfTheDistance() {
        let craft = CraftSurface(areaToMass: 0.02, reflectivity: 1.3), one = SunPressure.acceleration(at: Vec3(Astro.au, 0, 0), on: craft)
        XCTAssertEqual(one.x * 1000, 4.56e-6 * 1.3 * 0.02, accuracy: 1e-16); XCTAssertEqual(one.y, 0)
        XCTAssertEqual(SunPressure.acceleration(at: Vec3(0, 2 * Astro.au, 0), on: craft).y * 4, one.x, accuracy: one.x * 1e-12); XCTAssertEqual(SunPressure.acceleration(at: Vec3(0, 0, -Astro.au / 3), on: craft).z / -9, one.x, accuracy: one.x * 1e-12)
        XCTAssertEqual(SunPressure.flux(Astro.au), 1361, accuracy: 1e-9); XCTAssertEqual(SunPressure.flux(5.2 * Astro.au), 1361 / 27.04, accuracy: 1e-9)
    }
    func testShadowCutsTheLight() throws {
        let sky = EphemerisSnapshot(time: .campaignStart), centre = sky[.earth].position, away = centre.normalizedOrZero, craft = CraftSurface(areaToMass: 40, reflectivity: 1.9), field = try XCTUnwrap(ForceField(Perturbations(sunlight: true, ship: craft), craft)), i = Catalog.position(of: .earth), side = Vec3(0, 0, 1)
        func push(_ p: Vec3) -> Double { field.acceleration(at: p, bodies: sky.states, reference: i).length }
        let full = push(away * -20_000)
        XCTAssertEqual(full * 1000, 4.56e-6 * 1.9 * 40 * pow(Astro.au / (centre.length - 20_000), 2), accuracy: 1e-9)
        XCTAssertEqual(push(away * 20_000), 0, "No push in the umbra")
        // Straight across the edge of the shadow the push only grows.
        var last = 0.0, part = 0
        for k in 0...400 { let a = push(away * 20_000 + side * (6100 + Double(k))); XCTAssertGreaterThanOrEqual(a, last - full * 1e-9); if a > full * 0.01, a < full * 0.99 { part += 1 }; last = a }
        XCTAssertGreaterThan(part, 100); XCTAssertEqual(last / full, 1, accuracy: 0.001)
        let dark = PerturbationReadout(StateVector(position: away * 20_000, velocity: side * 4), around: .earth, craft: craft, in: sky), lit = PerturbationReadout(StateVector(position: away * -20_000, velocity: side * 4), around: .earth, craft: craft, in: sky)
        XCTAssertEqual(dark.region, .umbra); XCTAssertEqual(dark.light, 0); XCTAssertEqual(dark.flux, 0); XCTAssertEqual(dark.shadedBy, .earth)
        XCTAssertEqual(lit.region, .sunlit); XCTAssertEqual(lit.light, full, accuracy: full * 1e-9); XCTAssertEqual(lit.flux, 1361, accuracy: 60)
    }
    func testSunlightCarriesAProbeAway() throws {
        let sim = Simulation(), sail = CraftSurface(areaToMass: 40, reflectivity: 1.9)
        sim.issue(.placeInOrbit(.earth, DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: sim.time)))
        sim.issue(.launchProbe(.prograde, speed: 0)); sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, probe: sail)))
        let start = try XCTUnwrap(sim.fleet?.probes.first); XCTAssertEqual(start.twin, start.free)
        sim.advance(by: 60)
        // At first the path parts by half the push times the square of the time.
        let a = 4.56e-6 * 1.9 * 40 / 1000 * pow(Astro.au / sim.ephemeris[.earth].position.length, 2)
        XCTAssertEqual(try XCTUnwrap(sim.telemetry(of: sim.fleet!.probes[0]).drift), 0.5 * a * 3600, accuracy: 0.02 * 0.5 * a * 3600)
        sim.advance(by: 2 * day)
        let p = try XCTUnwrap(sim.fleet?.probes.first), t = sim.telemetry(of: p)
        XCTAssertGreaterThan(try XCTUnwrap(t.drift), 500)
        // The twin is a probe that never saw the light.
        let plain = Simulation(); plain.issue(.placeInOrbit(.earth, DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: plain.time))); plain.issue(.launchProbe(.prograde, speed: 0)); plain.issue(.perturbations(.standard)); plain.advance(by: 60); plain.advance(by: 2 * day)
        let alone = try XCTUnwrap(plain.fleet?.probes.first?.free), twin = try XCTUnwrap(p.twin)
        // The two clocks add their steps in a different order, which leaves less than a metre.
        XCTAssertEqual(alone.reference, twin.reference); XCTAssertLessThan((alone.local.position - twin.local.position).length, 0.001); XCTAssertNil(plain.fleet?.probes.first?.twin); XCTAssertNil(plain.telemetry(of: plain.fleet!.probes[0]).drift)
        // Switched off, the comparison goes away.
        sim.issue(.perturbations(.standard)); XCTAssertNil(sim.fleet?.probes.first?.twin)
    }

    // MARK: The engine

    func testForcesStartOffAndAreChecked() {
        let sim = Simulation(); XCTAssertEqual(sim.perturbations, .none); XCTAssertNil(sim.snapshot.perturbations); XCTAssertNil(sim.saved.perturbations)
        XCTAssertNotEqual(sim.issue(.perturbations(Perturbations(ship: CraftSurface(areaToMass: 200, reflectivity: 1.3)))), .applied); XCTAssertNotEqual(sim.issue(.perturbations(Perturbations(probe: CraftSurface(areaToMass: 1, reflectivity: 2.1)))), .applied)
        XCTAssertNotEqual(sim.issue(.perturbations(Perturbations(ship: CraftSurface(areaToMass: .nan, reflectivity: 1.3)))), .applied)
        XCTAssertNotEqual(sim.issue(.placeInOrbit(.earth, StateVector(position: Vec3(100, 0, 0), velocity: Vec3(0, 8, 0)))), .applied); XCTAssertNotEqual(sim.issue(.placeInOrbit(.earth, StateVector(position: Vec3(5e6, 0, 0), velocity: Vec3(0, 8, 0)))), .applied)
        XCTAssertEqual(sim.issue(.perturbations(.standard)), .applied); XCTAssertEqual(sim.snapshot.perturbations, .standard)
        let back = Simulation(); back.restore(sim.saved); XCTAssertEqual(back.perturbations, .standard)
        // Switched on and off again leaves no trace.
        let clean = Simulation(), used = Simulation(); used.issue(.perturbations(.standard)); used.issue(.perturbations(.none)); for s in [clean, used] { s.advance(by: 4000) }
        XCTAssertEqual(clean.snapshot.digest, used.snapshot.digest)
    }
    /// A recording that starts with the forces already on, as every one made in the app does, and a saved flight.
    func testRecordingStartedWithTheForcesOn() throws {
        let sim = Simulation(); sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 5, reflectivity: 1.6)))); sim.startRecording()
        for _ in 0..<600 { sim.step(realSeconds: 1.0 / 60) }
        let r = try XCTUnwrap(sim.stopRecording()), copy = try JSONDecoder().decode(FlightRecording.self, from: JSONEncoder().encode(r))
        XCTAssertTrue(copy.verify()); XCTAssertEqual(copy.replay().ship, sim.ship)
        let other = Simulation(); other.restore(try JSONDecoder().decode(SavedFlight.self, from: JSONEncoder().encode(sim.saved)))
        other.advance(by: 300); sim.advance(by: 300); XCTAssertEqual(other.ship.local, sim.ship.local)
    }
    /// Three flights that use the new forces, through a file and back, to the last bit.
    func testNewRecordingsReplayIdentically() throws {
        func check(_ name: String, _ fly: (Simulation) -> Void) throws {
            let sim = Simulation(); sim.startRecording(); fly(sim)
            let r = try XCTUnwrap(sim.stopRecording()), copy = try JSONDecoder().decode(FlightRecording.self, from: JSONEncoder().encode(r)), end = copy.replay()
            XCTAssertEqual(end.snapshot.digest, r.finalDigest, name); XCTAssertEqual(end.ship, sim.ship, name); XCTAssertEqual(end.fleet, sim.fleet, name); XCTAssertEqual(end.perturbations, sim.perturbations, name)
        }
        func run(_ s: Simulation, _ n: Int) { for k in 0..<n { s.step(realSeconds: k % 3 == 0 ? 0.0171 : 0.0166) } }
        try check("Sun-synchronous") { s in s.issue(.perturbations(.standard)); s.issue(.placeInOrbit(.earth, DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: s.time)!)); s.issue(.warp(1000)); run(s, 1500); s.issue(.plan(ManeuverNode(time: s.time + 3000, prograde: 0.05))); s.issue(.executeNode); run(s, 900) }
        try check("Molniya") { s in s.issue(.perturbations(.standard)); s.issue(.placeInOrbit(.earth, DriftOrbit.molniya(over: 90, at: s.time))); s.issue(.warp(1000)); run(s, 3000) }
        try check("Sunlight") { s in
            s.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 12, reflectivity: 1.8), probe: CraftSurface(areaToMass: 40, reflectivity: 1.9))))
            s.issue(.placeInOrbit(.earth, DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: s.time))); s.issue(.launchProbe(.prograde, speed: 0)); s.issue(.warp(1000)); run(s, 2000)
            // Settings changed on the way are part of the flight.
            s.issue(.perturbations(Perturbations(oblateness: false, sunlight: true, probe: CraftSurface(areaToMass: 5, reflectivity: 1.2)))); run(s, 500); s.issue(.perturbations(.standard)); run(s, 300)
        }
    }

    // MARK: Everything else still works with it

    func testVoyageRendezvousAndDockingWithRealFigures() throws {
        let sim = Simulation(); sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true)))
        let chart = Porkchop.window(from: .earth, to: .mars, after: sim.time, columns: 48, rows: 48), plan = try XCTUnwrap(chart.plan(x: 0.5, y: 0.5))
        XCTAssertTrue(sim.issue(.fly(plan, skipWait: true)).isApplied)
        for _ in 0..<8000 where sim.voyage != nil { if !sim.issue(.skipCoast).isApplied { sim.advance(by: 20) } }
        XCTAssertEqual(sim.ship.reference, .mars); XCTAssertNotNil(sim.lastVoyage); XCTAssertLessThan(sim.orbit.eccentricity, 0.1)
        for id in StationID.allCases {
            let sim = Simulation(); sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true)))
            if id != .meridianDock { sim.issue(.place(id.station.body, altitude: id.station.altitude * 0.8)) }
            XCTAssertEqual(sim.issue(.rendezvous(id)), .applied, id.name)
            for _ in 0..<20_000 where sim.voyage != nil { if !sim.issue(.skipCoast).isApplied { sim.advance(by: 5) } }
            for _ in 0..<4000 where !sim.isDocked { sim.advance(by: 0.5) }
            XCTAssertTrue(sim.isDocked, "\(id.name): range \(sim.dockingReadings?.range ?? -1)")
        }
    }
    func testNodeForecastFollowsTheRealField() throws {
        let sim = Simulation(); sim.issue(.perturbations(.standard))
        let n = ManeuverNode(time: sim.time + 9000, prograde: 0.1), f = sim.forecast(n)
        sim.advance(by: 9000)
        XCTAssertLessThan((sim.ship.local.position - f.state.position).length, 0.5)
    }
}
