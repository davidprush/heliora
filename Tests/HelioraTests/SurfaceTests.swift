import simd
import XCTest
@testable import HelioraCore
@testable import HelioraMetal

/// Ground, landmarks, landing, air and the way they are saved.
final class SurfaceTests: XCTestCase {
    private func run(_ sim: Simulation, seconds: Double, until done: (() -> Bool)? = nil) {
        for _ in 0..<Int(seconds * 30) { sim.step(realSeconds: 1 / 30); if done?() == true { return } }
    }
    private func hovering(_ id: BodyID, _ latitude: Double, _ longitude: Double, height: Double = 0.4, rules: FlightRules? = nil) -> Simulation {
        let sim = Simulation()
        if let rules { sim.issue(.newFlight(rules)) }
        XCTAssertTrue(sim.issue(.placeOver(id, SurfacePoint(latitude: latitude, longitude: longitude), height: height)).isApplied)
        return sim
    }

    // MARK: Ground

    func testMeasuredHeights() {
        let earth = HeightField.of(.earth)!, mars = HeightField.of(.mars)!, moon = HeightField.of(.moon)!
        func peak(_ f: HeightField, _ latitude: Double, _ longitude: Double, reach: Double) -> Double {
            var best = -Double.infinity
            for i in -12...12 { for j in -12...12 { best = max(best, f.height(Landmark.direction(latitude: latitude + Double(i) / 12 * reach, longitude: longitude + Double(j) / 12 * reach))) } }
            return best
        }
        XCTAssertEqual(peak(earth, 27.988, 86.925, reach: 0.1), 8.85, accuracy: 0.5)
        XCTAssertEqual(peak(mars, 18.65, 226.2, reach: 2), 21.9, accuracy: 1.6)
        XCTAssertLessThan(mars.height(Landmark.direction(latitude: -42.4, longitude: 70.5)), -5)
        XCTAssertLessThan(moon.height(Landmark.direction(latitude: 0.67, longitude: 23.47)), -1)
        XCTAssertTrue(earth.sample(Landmark.direction(latitude: 0, longitude: 200)).isSea)
        XCTAssertTrue(HeightField.of(.titan)!.sample(Landmark.direction(latitude: 68, longitude: 50)).isSea)
    }
    func testEveryWorldWithGroundIsSane() {
        var random = SeededRandom(seed: 5)
        for b in Catalog.bodies {
            guard let f = HeightField.of(b.id) else { continue }
            for _ in 0..<60 {
                let d = Landmark.direction(latitude: asin(random.range(-1, 1)).degrees, longitude: random.range(0, 360)), h = f.height(d)
                XCTAssertTrue(h.isFinite, b.name); XCTAssertTrue(f.range.contains(h), "\(b.name) \(h) \(f.range)")
                XCTAssertEqual(f.height(d), h)
            }
        }
        XCTAssertGreaterThanOrEqual(Catalog.bodies.filter { HeightField.of($0.id) != nil }.count, 27)
    }
    /// Tiles that meet, on one face or across the edge of the cube, share the ground along their border.
    func testTilesMeetWithoutCracks() {
        for level in [0, 5, 14] {
            var random = SeededRandom(seed: UInt64(level) + 1)
            for _ in 0..<80 {
                let d = Vec3(random.range(-1, 1), random.range(-1, 1), random.range(-1, 1)).normalizedOrZero, t = CubeTile.holding(d, level: level)
                XCTAssertGreaterThan(t.direction.dot(d), cos(t.size * 1.1))
                let edge = t.direction(SIMD2(1, random.range(-0.99, 0.99))), beyond = CubeTile.holding((edge + (edge - t.direction) * 0.02).normalizedOrZero, level: level)
                XCTAssertNotEqual(beyond, t)
                XCTAssertLessThan((beyond.direction - edge).length, beyond.size * 0.9)
            }
        }
        for t in CubeTile.roots { for c in t.children { XCTAssertEqual(c.parent, t) } }
    }
    func testTheShipLandsOnTheGroundThatIsDrawn() throws {
        let renderer = try Renderer()
        for id in [BodyID.earth, .mars, .moon, .titan, .europa, .io, .pluto, .miranda] {
            let f = HeightField.of(id)!, d = Landmark.direction(latitude: 21, longitude: 77)
            for level in [2, 11, f.finestLevel] where level <= f.finestLevel {
                let e = try renderer.groundDifference(id, tile: .holding(d, level: level))
                XCTAssertLessThan(e.worst, level < 8 ? 0.4 : 0.02, "\(id.name) level \(level)")
            }
        }
    }
    func testTerrainStaysWithinItsMemory() throws {
        let r = try Renderer(), g = try r.makeGround()
        XCTAssertLessThan(g.bytes, 768 << 20)
        let sim = hovering(.mars, -10.5, 287.5, height: 2)
        sim.advance(by: 1 / 60)
        let rig = CameraRig.flight(.surface), scene = SceneBuilder().flight(sim, rig: rig, size: [2560, 1600], options: .init(), clock: 0), t = try XCTUnwrap(scene.terrain), pose = scene.pose
        XCTAssertEqual(t.anchor.opacity, 1, accuracy: 1e-9)
        for _ in 0..<30 { XCTAssertLessThanOrEqual(g.plan(t, pose: pose, aspect: 1.6).made.count, 12) }
        var still = t
        still.isComplete = true
        let plan = g.plan(still, pose: pose, aspect: 1.6)
        XCTAssertGreaterThan(plan.draws.count, 60); XCTAssertLessThanOrEqual(g.tilesHeld, TerrainRenderer.slots)
        // Settled ground needs no more work.
        XCTAssertEqual(g.plan(still, pose: pose, aspect: 1.6).made.count, 0)
        XCTAssertFalse(plan.rocks.isEmpty)
    }

    // MARK: Landmarks

    func testEveryMajorMoonAndPlanetHasNamedPlaces() {
        for b in Catalog.bodies where HeightField.of(b.id) != nil { XCTAssertFalse(Landmark.on(b.id).isEmpty, b.name) }
        XCTAssertEqual(Set(Landmark.all.map(\.id)).count, Landmark.all.count)
        for l in Landmark.all {
            XCTAssertTrue((-90...90).contains(l.latitude) && (0..<360).contains(l.longitude), l.name); XCTAssertFalse(l.note.isEmpty)
            let p = SurfacePoint(SurfacePoint(l).direction)
            XCTAssertEqual(p.latitude, l.latitude, accuracy: 1e-6); XCTAssertEqual(remainder(p.longitude - l.longitude, 360) * cos(l.latitude.radians), 0, accuracy: 1e-6)
        }
        XCTAssertEqual(Landmark.named("Olympus Mons", on: .mars)?.latitude ?? 0, 18.65, accuracy: 0.01)
    }
    /// Longitude 0 of a locked moon faces its planet, which places the real near side of the Moon towards Earth.
    func testLockedMoonsShowTheirNearSide() {
        let sky = Simulation().ephemeris
        for b in Catalog.bodies where b.parent != nil && b.parent != .sol && b.id != .charon {
            let d = b.orientation(at: sky.time).inverse.act((sky[b.parent!].position - sky[b.id].position).normalizedOrZero)
            XCTAssertGreaterThan(d.x, 0.80, b.name)
        }
    }

    // MARK: Landing

    func testAssistedLandingIsSoftAndStill() {
        for (id, latitude, longitude) in [(BodyID.moon, 0.67, 23.47), (.mars, -5.4, 137.8), (.titan, -10, 195), (.earth, 23.4, 13), (.phobos, 10, 200)] {
            let sim = hovering(id, latitude, longitude)
            XCTAssertTrue(sim.issue(.land(nil)).isApplied, id.name)
            var hits: [Double] = []
            for _ in 0..<30 * 400 where !sim.surface.isLanded { sim.step(realSeconds: 1 / 30); for e in sim.drainEvents() { if case .touchdown(let v) = e { hits.append(v) } } }
            XCTAssertTrue(sim.surface.isLanded, id.name); XCTAssertEqual(sim.readings.regime, .landed)
            XCTAssertLessThan(hits.max() ?? 99, 2.5, id.name); XCTAssertEqual(sim.surface.gearHealth, 1)
            XCTAssertLessThan(sim.readings.slope, 12, id.name)
            // Parked for 120 frames: the ship may not move against the ground by a tenth of a millimetre.
            let body = Catalog.body(id), here = body.orientation(at: sim.time).inverse.act(sim.ship.local.position)
            for _ in 0..<120 { sim.step(realSeconds: 1 / 60); XCTAssertLessThan((body.orientation(at: sim.time).inverse.act(sim.ship.local.position) - here).length, 1e-7) }
        }
    }
    func testParkedCameraHoldsStill() {
        let sim = hovering(.moon, 0.67, 23.47)
        sim.issue(.placeOnGround(.moon, SurfacePoint(latitude: 0.67, longitude: 23.47), heading: 40))
        let builder = SceneBuilder(), rig = CameraRig.flight(.surface)
        var first: Vec3?
        for _ in 0..<120 {
            sim.step(realSeconds: 1 / 60)
            let a = builder.flight(sim, rig: rig, size: [1280, 800], options: .init(), clock: 0).terrain!.anchor.camera
            if let f = first { XCTAssertLessThan((a - f).length, 2e-6) } else { first = a }
        }
    }
    func testGearIsHurtOnlyInTheHarderModes() {
        for (mode, hurt) in [(FlightRules.freeFlight, false), (.fullSystems, true), (.hardcore, true)] {
            let sim = hovering(.moon, 0.67, 23.47, height: 0.012, rules: mode)
            var save = sim.saved
            save.surface = SurfaceState()
            save.surface!.gearDown = true; save.surface!.gearExtension = 1
            save.ship.local.velocity -= save.ship.local.position.normalizedOrZero * 0.0045
            sim.restore(save)
            var events: [SimulationEvent] = []
            run(sim, seconds: 30) { events += sim.drainEvents(); return sim.surface.isLanded }
            XCTAssertTrue(sim.surface.isLanded, "\(mode.hasSystems)")
            XCTAssertEqual(sim.surface.gearHealth < 1, hurt, "\(mode.hasSystems)"); XCTAssertEqual(events.contains(.gearDamaged), hurt, "\(mode.hasSystems)")
        }
    }
    func testACrashInFreeFlightOnlyBounces() {
        let sim = hovering(.moon, 0.67, 23.47, height: 1)
        var save = sim.saved
        save.surface = nil
        save.ship.local.velocity -= save.ship.local.position.normalizedOrZero * 0.3
        sim.restore(save)
        run(sim, seconds: 40)
        XCTAssertTrue(sim.drainEvents().contains(.hardContact(.moon)))
        XCTAssertGreaterThan(sim.readings.clearance, 0); XCTAssertEqual(sim.surface.gearHealth, 1); XCTAssertNil(sim.systems.damage.worst)
    }
    func testTakeOffAndClimbToOrbit() {
        let sim = Simulation()
        sim.issue(.placeOnGround(.moon, SurfacePoint(latitude: 0.67, longitude: 23.47), heading: 0))
        run(sim, seconds: 1)
        XCTAssertFalse(sim.issue(.throttle(1)).isApplied && sim.driveThrottle > 0)
        XCTAssertTrue(sim.issue(.takeOff).isApplied)
        run(sim, seconds: 30)
        XCTAssertFalse(sim.surface.isLanded); XCTAssertGreaterThan(sim.readings.clearance, 0.02)
        XCTAssertTrue(sim.issue(.ascend).isApplied)
        sim.issue(.warp(10))
        run(sim, seconds: 400) { sim.surface.assist == nil }
        XCTAssertGreaterThan(sim.orbit.periapsis, 1737.4 + 10); XCTAssertLessThan(sim.orbit.eccentricity, 0.05)
    }
    func testSteepGroundIsAvoided() {
        for (id, l) in [(BodyID.earth, "Mount Everest"), (.mars, "Valles Marineris")] {
            let g = GroundModel.of(id)!, d = g.landingSpot(near: SurfacePoint(Landmark.named(l, on: id)!).direction)
            XCTAssertLessThan(g.flatness(d).slope, 12, l)
        }
        let up = Vec3(0, 0, 1), n = GroundModel.of(.jupiter)!.normal(up)
        XCTAssertEqual(n.dot(up), 1, accuracy: 1e-9)
    }
    func testGiantsHaveAFloor() {
        for id in [BodyID.jupiter, .saturn, .uranus, .neptune] {
            let sim = hovering(id, 0, 0, height: -5)
            var save = sim.saved
            save.surface = nil
            save.ship.local.velocity -= save.ship.local.position.normalizedOrZero * 0.2
            sim.restore(save)
            run(sim, seconds: 900) { sim.surface.assist != nil }
            run(sim, seconds: 60)
            XCTAssertTrue(sim.drainEvents().contains(.deckFloor(id)), id.name)
            XCTAssertGreaterThan(sim.readings.clearance, -GroundModel.of(id)!.floor! * 1.05, id.name)
            XCTAssertFalse(sim.issue(.land(nil)).isApplied)
        }
    }

    // MARK: Air

    func testAirAtTheGround() {
        for (id, density, pressure) in [(BodyID.earth, 1.225, 1.013), (.mars, 0.020, 0.0061), (.venus, 65, 92), (.titan, 5.4, 1.45)] {
            let a = AtmosphereProfile.of(id)!
            XCTAssertEqual(a.density(at: 0) / density, 1, accuracy: 0.12, id.name); XCTAssertEqual(a.pressure(at: 0) / pressure, 1, accuracy: 0.12, id.name)
            XCTAssertLessThan(a.density(at: a.scaleHeight * 3), a.density(at: 0) * 0.12)
        }
        for id in [BodyID.moon, .mercury, .europa] { XCTAssertNil(AtmosphereProfile.of(id), id.name) }
    }
    func testDragOpposesFlightAndGrowsWithSpeed() {
        let slow = Aerodynamics.forces(air: Vec3(100, 0, 0), density: 1.2, mass: 150_000), belly = Aerodynamics.forces(air: Vec3(70, 0, -70), density: 1.2, mass: 150_000)
        XCTAssertGreaterThan(slow.drag, 0); XCTAssertGreaterThan(belly.drag, slow.drag * 5); XCTAssertGreaterThan(belly.lift.z, 0)
        XCTAssertEqual(Aerodynamics.forces(air: Vec3(100, 0, 0), density: 2.4, mass: 150_000).drag, slow.drag * 2, accuracy: 1e-12)
        XCTAssertEqual(Aerodynamics.forces(air: Vec3(100, 0, 0), density: 0, mass: 150_000).drag, 0)
    }
    func testEntryHeatFollowsSuttonAndGraves() {
        let k = AtmosphereProfile.of(.earth)!.heating, q = Aerodynamics.heating(density: 1e-4, speed: 7500, constant: k)
        XCTAssertEqual(q, 1.7415e-4 * sqrt(1e-4 / 2.5) * pow(7500, 3) / 1e6, accuracy: q * 0.08)
        XCTAssertEqual(Aerodynamics.heating(density: 1e-4, speed: 15_000, constant: k) / q, 8, accuracy: 1e-9)
        XCTAssertEqual(Aerodynamics.heating(density: 4e-4, speed: 7500, constant: k) / q, 2, accuracy: 1e-9)
    }
    func testLowOrbitDecaysButVacuumDoesNot() {
        func loss(_ id: BodyID) -> Double {
            let sim = Simulation()
            sim.issue(.place(id, altitude: 85))
            let before = sim.orbit.semiMajorAxis
            run(sim, seconds: 60)
            return before - sim.orbit.semiMajorAxis
        }
        XCTAssertGreaterThan(loss(.earth), 1); XCTAssertEqual(loss(.moon), 0, accuracy: 0.01)
    }

    // MARK: Saves

    func testALandedFlightIsSavedAndResumed() throws {
        let a = Simulation()
        a.issue(.placeOnGround(.titan, SurfacePoint(latitude: -10, longitude: 195), heading: 90))
        run(a, seconds: 1)
        let b = Simulation()
        b.restore(try JSONDecoder().decode(SavedFlight.self, from: JSONEncoder().encode(a.saved)))
        run(b, seconds: 1)
        XCTAssertTrue(b.surface.isLanded); XCTAssertEqual(b.ship.reference, .titan)
        XCTAssertEqual(b.readings.point.latitude, a.readings.point.latitude, accuracy: 1e-9); XCTAssertEqual(b.readings.point.longitude, a.readings.point.longitude, accuracy: 1e-9)
    }
    /// A flight that never comes near the ground writes the same file as 1.1.0, so older saves and recordings still work.
    func testFlightsInSpaceKeepTheOldFormat() throws {
        let sim = Simulation()
        run(sim, seconds: 2)
        let save = String(decoding: try JSONEncoder().encode(sim.saved), as: UTF8.self), snapshot = String(decoding: try JSONEncoder().encode(sim.snapshot), as: UTF8.self)
        XCTAssertFalse(save.contains("\"surface\"")); XCTAssertFalse(snapshot.contains("\"surface\""))
        XCTAssertNil(try JSONDecoder().decode(SavedFlight.self, from: Data(save.utf8)).surface)
    }
    func testALandingReplaysToTheSameState() throws {
        let sim = Simulation()
        sim.issue(.placeOver(.mars, SurfacePoint(latitude: -5.4, longitude: 137.8), height: 0.08))
        sim.startRecording()
        sim.issue(.land(nil))
        for i in 0..<60 * 400 where !sim.surface.isLanded { if i == 40 { sim.submit(.gear(down: true)) }; sim.step(realSeconds: 1 / 60) }
        XCTAssertTrue(sim.surface.isLanded)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        XCTAssertTrue(try JSONDecoder().decode(FlightRecording.self, from: JSONEncoder().encode(r)).verify())
    }
}
