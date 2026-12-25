import simd
import XCTest
@testable import HelioraCore

final class SystemsTests: XCTestCase {
    private let ship = ShipSpecification()
    private func full() -> Simulation { let s = Simulation(); s.issue(.newFlight(.fullSystems)); return s }
    private func run(_ sim: Simulation, _ seconds: Double, warp: Double = 1) { sim.issue(.warp(warp)); for _ in 0..<Int(seconds * 60 / warp) { sim.step(realSeconds: 1 / 60) } }

    // MARK: Heat

    func testExtendedPlantSettlesWhereVersion1Did() {
        for throttle in [0.0, 0.3, 1.0] {
            var plant = ThermalPlant(), t = 620.0
            for _ in 0..<400 { t = plant.step(temperature: t, throttle: throttle, sensorHeat: 0, extraHeat: 0, solarFlux: 0, sunDirection: Vec3(1, 0, 0), seconds: 10, ship: ship, damage: ShipDamage()) }
            // Only the electronics are new.
            XCTAssertEqual(t, ThermalModel.equilibrium(throttle: throttle, ship: ship), accuracy: throttle == 0 ? 22 : 2)
            XCTAssertEqual(plant.stored, 0)
        }
    }
    func testHeatBalances() {
        var plant = ThermalPlant(), t = 900.0, energy = 0.0
        plant.command = 0
        let start = ship.heatCapacity * t
        for i in 0..<4000 {
            t = plant.step(temperature: t, throttle: i < 1200 ? 1 : 0, sensorHeat: 7e6, extraHeat: 0, solarFlux: 1361, sunDirection: Vec3(0, 0, 1), seconds: 0.05, ship: ship, damage: ShipDamage())
            energy += (plant.budget.produced - plant.budget.radiated) * 0.05
        }
        XCTAssertGreaterThan(plant.stored, 0)
        // Every joule is in the loop, in the sink or in space.
        XCTAssertEqual(ship.heatCapacity * t + plant.stored, start + energy, accuracy: abs(energy) * 1e-6)
    }
    func testStepSizeHardlyMatters() {
        func end(_ h: Double) -> (Double, Double) {
            var p = ThermalPlant(), t = 700.0
            p.command = 0; p.deployment = 0
            for _ in 0..<Int(40 / h) { t = p.step(temperature: t, throttle: 1, sensorHeat: 0, extraHeat: 0, solarFlux: 0, sunDirection: Vec3(1, 0, 0), seconds: h, ship: ship, damage: ShipDamage()) }
            return (t, p.stored)
        }
        let fine = end(0.01), coarse = end(0.5)
        XCTAssertEqual(fine.0, coarse.0, accuracy: 15); XCTAssertEqual(fine.1, coarse.1, accuracy: 1.5e9)
    }
    func testFoldedRadiatorsCountDownToShutdown() {
        let sim = full()
        sim.issue(.radiators(0)); run(sim, 10)
        XCTAssertEqual(sim.systems.thermal.deployment, 0)
        sim.issue(.throttle(1))
        var events: [SimulationEvent] = [], seconds = 0.0
        while sim.systems.thermal.state != .shutdown, seconds < 400 { sim.step(realSeconds: 0.05); seconds += 0.05; events += sim.drainEvents() }
        XCTAssertGreaterThan(seconds, 45, "The sink buys time"); XCTAssertLessThan(seconds, 200)
        let order = [SimulationEvent.thermalWarning, .thermalCritical, .heatShutdown].map { events.firstIndex(of: $0) ?? -1 }
        XCTAssertEqual(order, order.sorted()); XCTAssertGreaterThanOrEqual(order[0], 0)
        XCTAssertEqual(sim.throttleLimit, 0); XCTAssertEqual(sim.ship.throttle, 0)
        // The drive stays off even when asked, and comes back once the panels have cooled the ship.
        sim.issue(.throttle(1)); let v = sim.ship.propellant; sim.step(realSeconds: 0.05)
        XCTAssertEqual(sim.ship.propellant, v)
        sim.issue(.throttle(0)); sim.issue(.radiators(1)); run(sim, 120)
        XCTAssertTrue(sim.drainEvents().contains(.heatRestored)); XCTAssertEqual(sim.throttleLimit, 1)
        run(sim, 2400, warp: 50)
        XCTAssertLessThan(sim.systems.thermal.sinkLevel, 0.01, "The sink empties through the open panels")
    }
    func testRadiatorsMoveOverEightSeconds() {
        let sim = full()
        sim.issue(.radiators(0)); run(sim, 4)
        XCTAssertEqual(sim.systems.thermal.deployment, 0.5, accuracy: 0.02); XCTAssertTrue(sim.systems.thermal.isMoving)
        run(sim, 5); XCTAssertEqual(sim.systems.thermal.deployment, 0); XCTAssertFalse(sim.systems.thermal.isMoving)
    }
    func testDirectionMatters() {
        XCTAssertGreaterThan(ThermalPlant.facing(Vec3(0, 0, 1)), 0.95); XCTAssertLessThan(ThermalPlant.facing(Vec3(1, 0, 0)), 0.01)
        func settle(_ sun: Vec3) -> Double {
            var p = ThermalPlant(), t = 600.0
            for _ in 0..<200 { t = p.step(temperature: t, throttle: 0, sensorHeat: 0, extraHeat: 0, solarFlux: 1361 * 100, sunDirection: sun, seconds: 20, ship: ship, damage: ShipDamage()) }
            XCTAssertLessThan(p.signature(ship: ship, throttle: 0, towards: Vec3(1, 0, 0)), p.signature(ship: ship, throttle: 0, towards: Vec3(0, 0, 1)))
            return t
        }
        XCTAssertGreaterThan(settle(Vec3(0, 0, 1)), settle(Vec3(1, 0, 0)) + 100, "Close to the Sun, panels run cooler edge-on")
    }
    func testFoldingHidesTheShip() {
        let sim = full()
        run(sim, 60)
        let open = sim.infraredSignature
        sim.issue(.radiators(0)); run(sim, 20)
        XCTAssertLessThan(sim.infraredSignature, open / 3)
        let dark = sim.systems.sensors.exposure(signature: sim.infraredSignature)
        sim.issue(.radar(true))
        XCTAssertGreaterThan(sim.systems.sensors.exposure(signature: sim.infraredSignature), dark * 1.5, "Active radar gives the ship away")
    }

    // MARK: Damage

    func testHitsFollowDirectionAndRepeat() {
        var bow = 0, stern = 0
        for i in 0..<200 {
            var d = ShipDamage(), e = ShipDamage()
            let hit = ImpactReport(energy: 1e9, direction: Vec3(-1, 0, 0), kind: .laser), roll = Double(i) / 200
            let first = d.absorb(hit, direction: Vec3(-1, 0, 0), roll: roll), second = e.absorb(hit, direction: Vec3(-1, 0, 0), roll: roll)
            XCTAssertEqual(first.map(\.0), second.map(\.0)); XCTAssertEqual(d, e)
            let worst = Compartment.allCases.min { d[$0].integrity < d[$1].integrity }!
            if worst.position.x > 0 { bow += 1 } else if worst.position.x < 0 { stern += 1 }
        }
        XCTAssertGreaterThan(bow, stern * 2, "A shot from ahead lands forward")
    }
    func testEnergyIsShared() {
        var d = ShipDamage()
        _ = d.absorb(ImpactReport(energy: 1e9, direction: Vec3(1, 0, 0), kind: .railgun, compartment: .reactor), direction: Vec3(1, 0, 0), roll: 0)
        let taken = Compartment.allCases.map { (1 - d[$0].integrity) * $0.toughness }.reduce(0, +)
        XCTAssertEqual(taken, 1e9, accuracy: 1); XCTAssertLessThan(d[.reactor].integrity, 0.8)
    }
    private func hurt(_ sim: Simulation, _ c: Compartment, to integrity: Double) {
        final class Once: SimulationExtension { let identifier = "once"; var hit: ImpactReport?; func handle(_ e: SimulationEvent) {}; func step(seconds: Double, simulation: Simulation) -> [ExtensionCommand] { defer { hit = nil }; return hit.map { [.damage($0)] } ?? [] } }
        let o = Once()
        o.hit = ImpactReport(energy: (sim.systems.damage[c].integrity - integrity) * c.toughness / 0.95, direction: Vec3(1, 0, 0), kind: .laser, compartment: c)
        sim.extensions.register(o); sim.step(realSeconds: 1e-6); sim.extensions.remove("once")
        XCTAssertEqual(sim.systems.damage[c].integrity, integrity, accuracy: 1e-3)
    }
    func testDamageDegradesTheShip() {
        let whole = full()
        whole.issue(.throttle(1)); run(whole, 2)
        for (c, check) in [(Compartment.nozzle, { (s: Simulation) in s.properAcceleration }), (.reactor, { $0.properAcceleration }), (.tanks, { $0.properAcceleration })] {
            let sim = full()
            hurt(sim, c, to: 0.45); sim.issue(.throttle(1)); run(sim, 2)
            XCTAssertLessThan(check(sim), check(whole) * 0.8, c.title); XCTAssertGreaterThan(check(sim), 0)
        }
        let lost = full()
        hurt(lost, .reactor, to: 0); lost.issue(.throttle(1)); run(lost, 1)
        XCTAssertEqual(lost.properAcceleration, 0); XCTAssertFalse(lost.issue(.transfer(.moon)).isApplied); XCTAssertTrue(lost.ship.local.position.x.isFinite)
    }
    func testLostPanelsRaiseTheLoad() {
        func load(_ lost: Int) -> Double {
            let sim = full()
            for c in Compartment.radiators.prefix(lost) { hurt(sim, c, to: 0); sim.issue(.isolate(c, true)) }
            sim.issue(.throttle(1)); run(sim, 300, warp: 10)
            return sim.radiatorLoad
        }
        let none = load(0), three = load(3)
        // The heat sink opens at 1,560 K and holds the load there while it fills.
        XCTAssertGreaterThan(three, none * 1.5)
        var d = ShipDamage(); d[.radiatorPortFore].integrity = 0
        XCTAssertEqual(ThermalPlant().capacity(ship: ship, damage: d) / ThermalPlant().capacity(ship: ship, damage: ShipDamage()), 5.0 / 6, accuracy: 1e-9)
    }
    func testLeaksStopWhenSealed() {
        let sim = full()
        hurt(sim, .tanks, to: 0.5)
        let before = sim.ship.propellant; run(sim, 10)
        XCTAssertEqual(before - sim.ship.propellant, 160, accuracy: 5)
        sim.issue(.isolate(.tanks, true)); let sealed = sim.ship.propellant; run(sim, 10)
        XCTAssertEqual(sim.ship.propellant, sealed); XCTAssertEqual(sim.performance.maxThrust, ship.maxThrust / 2, accuracy: 1)
        hurt(sim, .radiatorPortMid, to: 0.3); run(sim, 60, warp: 10)
        let coolant = sim.systems.damage.coolant
        XCTAssertLessThan(coolant, 0.99)
        sim.issue(.isolate(.radiatorPortMid, true)); run(sim, 60, warp: 10)
        XCTAssertEqual(sim.systems.damage.coolant, coolant)
    }
    func testLostThrustersTurnUnevenly() {
        let whole = full(), sim = full()
        hurt(sim, .thrusterBowPort, to: 0)
        for s in [whole, sim] { s.issue(.hold(.free)); s.issue(.steer(FlightInput(rotation: Vec3(0, 1, 0)))); run(s, 0.5) }
        XCTAssertLessThan(abs(whole.ship.angularVelocity.x), 1e-9); XCTAssertGreaterThan(abs(sim.ship.angularVelocity.x), 1e-3)
        XCTAssertLessThan(abs(sim.ship.angularVelocity.y), abs(whole.ship.angularVelocity.y))
        // The assisted hold still brings the ship to its heading.
        sim.issue(.steer(FlightInput())); sim.issue(.hold(.retrograde)); run(sim, 60)
        XCTAssertLessThan(sim.ship.forward.dot(sim.ship.local.velocity.normalizedOrZero), -0.99)
    }
    func testRepairNeedsTimeAndSpares() {
        let sim = full()
        hurt(sim, .avionics, to: 0.4)
        XCTAssertTrue(sim.issue(.repair(.avionics)).isApplied)
        run(sim, 60); let part = sim.systems.damage[.avionics].integrity
        XCTAssertEqual(part, 0.6, accuracy: 0.02)
        sim.issue(.isolate(.avionics, true)); run(sim, 40)
        XCTAssertGreaterThan(sim.systems.damage[.avionics].integrity - part, 0.24, "Sealed parts are repaired twice as fast")
        run(sim, 60)
        XCTAssertEqual(sim.systems.damage[.avionics].integrity, 1); XCTAssertNil(sim.systems.damage.repairing); XCTAssertTrue(sim.drainEvents().contains(.compartmentRepaired(.avionics)))
        XCTAssertEqual(sim.systems.damage.spares, ShipDamage.fullSpares - 0.6 * ShipDamage.sparesPerRepair, accuracy: 20)
        XCTAssertFalse(sim.issue(.repair(.avionics)).isApplied)
        sim.issue(.refuel); XCTAssertEqual(sim.systems.damage.spares, ShipDamage.fullSpares)
    }
    func testDamageMidTransferStillArrivesOrStops() {
        let sim = full()
        sim.issue(.transfer(.moon)); run(sim, 6000, warp: 100)
        XCTAssertNotNil(sim.transfer)
        hurt(sim, .nozzle, to: 0.6)
        sim.issue(.warp(1000)); var n = 0
        while sim.transfer != nil, n < 60_000 { sim.step(realSeconds: 1 / 60); n += 1 }
        XCTAssertEqual(sim.ship.reference, .moon); XCTAssertLessThan(sim.orbit.eccentricity, 0.2)
        let lost = full()
        lost.issue(.transfer(.moon)); run(lost, 6000, warp: 100); hurt(lost, .nozzle, to: 0)
        XCTAssertNil(lost.transfer); XCTAssertTrue(lost.shipState.position.x.isFinite)
    }

    // MARK: Sensors

    func testRangesFollowPhysics() {
        XCTAssertEqual(SensorSuite.infraredRange(watts: 4e6) / SensorSuite.infraredRange(watts: 1e6), 2, accuracy: 1e-9)
        XCTAssertEqual(SensorSuite.radarRange(crossSection: 1600) / SensorSuite.radarRange(crossSection: 100), 2, accuracy: 1e-9)
        XCTAssertLessThan(SensorSuite.lidarRange(crossSection: 100), SensorSuite.radarRange(crossSection: 100)); XCTAssertEqual(SensorSuite.infraredRange(watts: 1e9, sensitivity: 0), 0)
    }
    func testPlanetsAndMoonsBlockSight() {
        let eph = EphemerisSnapshot(time: .campaignStart), e = eph[.earth].position, m = eph[.moon].position, side = Vec3(0, 0, 1)
        XCTAssertEqual(SensorSuite.occluder(from: e + Vec3(9000, 0, 0), to: e - Vec3(9000, 0, 0), bodies: eph), .earth)
        XCTAssertNil(SensorSuite.occluder(from: e + Vec3(9000, 0, 0) + side * 9000, to: e - Vec3(9000, 0, 0) + side * 9000, bodies: eph))
        let out = (m - e).normalizedOrZero
        XCTAssertEqual(SensorSuite.occluder(from: m - out * 5000, to: m + out * 5000, bodies: eph), .moon)
    }
    func testSunBlindsInfrared() {
        let ship = Vec3(Astro.au, 0, 0)
        XCTAssertEqual(SensorSuite.glare(observer: ship, target: ship + Vec3(-1e5, 1000, 0)), 0); XCTAssertEqual(SensorSuite.glare(observer: ship, target: ship + Vec3(1e5, 0, 0)), 1); XCTAssertEqual(SensorSuite.glare(observer: ship, target: ship + Vec3(0, 1e5, 0)), 1)
    }
    private func drone(_ sim: Simulation) -> SensorTrack? { sim.systems.contacts.first { $0.kind == .targetDrone }.flatMap { c in sim.systems.tracks.first { $0.id == c.id } } }

    func testRadarSharpensATrack() throws {
        let sim = full()
        run(sim, 30)
        let passive = try XCTUnwrap(drone(sim))
        XCTAssertEqual(passive.source, .infrared); XCTAssertGreaterThan(passive.uncertainty, 0.5); XCTAssertEqual(passive.classification, .hostile)
        sim.issue(.radar(true)); sim.issue(.lidar(true)); run(sim, 15)
        let active = try XCTUnwrap(drone(sim)), truth = sim.systems.contacts.first { $0.kind == .targetDrone }!.state(at: sim.time)
        XCTAssertEqual(active.status, .locked); XCTAssertLessThan(active.uncertainty, passive.uncertainty / 10); XCTAssertGreaterThan(active.confidence, 0.9)
        XCTAssertLessThan((active.state.position - truth.position).length, active.uncertainty * 5); XCTAssertLessThan((active.state.velocity - truth.velocity).length, 0.01)
        XCTAssertTrue(sim.drainEvents().contains(.trackLocked(active.id)))
    }
    func testEstimateStaysWithinItsError() throws {
        let sim = full()
        var far = 0, looks = 0
        for _ in 0..<120 {
            run(sim, 1)
            for t in sim.systems.tracks where t.status == .tracking { let c = sim.systems.contacts.first { $0.id == t.id }!; looks += 1; if (t.state.position - c.state(at: sim.time).position).length > 4 * t.uncertainty { far += 1 } }
        }
        XCTAssertGreaterThan(looks, 300); XCTAssertLessThan(Double(far) / Double(looks), 0.03)
    }
    func testTrackCoastsBehindAPlanetAndIsLost() throws {
        let sim = Simulation()
        sim.issue(.rules(.fullSystems)); run(sim, 12)
        let id = try XCTUnwrap(drone(sim)?.id)
        // A contact on the far side of Earth, in the same orbit.
        final class Mover: SimulationExtension { let identifier = "m"; var c: Contact?; func handle(_ e: SimulationEvent) {}; func step(seconds: Double, simulation: Simulation) -> [ExtensionCommand] { defer { c = nil }; return c.map { [.spawn($0)] } ?? [] } }
        let m = Mover()
        var c = sim.systems.contacts.first { $0.id == id }!
        c.id = UUID(); c.local = StateVector(position: -sim.ship.local.position, velocity: -sim.ship.local.velocity); c.epoch = sim.time
        m.c = c; sim.extensions.register(m); run(sim, 30)
        XCTAssertNil(sim.systems.tracks.first { $0.id == c.id }, "Earth is in the way")
        XCTAssertNotNil(sim.systems.tracks.first { $0.id == id })
        hurt(sim, .avionics, to: 0); run(sim, 20)
        XCTAssertEqual(sim.systems.tracks.first { $0.id == id }?.status, .coasting, "A blind ship carries the track forward")
        run(sim, 100); XCTAssertTrue(sim.systems.tracks.isEmpty)
        XCTAssertTrue(sim.drainEvents().contains(.trackLost(id)))
    }
    func testLightDelayOnlyInHardcore() throws {
        func miss(_ rules: FlightRules) throws -> (Double, SensorTrack, stale: Double) {
            let sim = Simulation()
            sim.issue(.newFlight(rules)); sim.issue(.place(.earth, altitude: 90_000)); run(sim, 30)
            let t = try XCTUnwrap(sim.systems.tracks.filter { $0.reference == .sol }.min { $0.id.uuidString < $1.id.uuidString }), c = sim.systems.contacts.first { $0.id == t.id }!
            let now = c.state(at: sim.time)
            return ((t.state.position - now.position).length, t, (now.velocity - sim.shipState.velocity).length * t.lightDelay)
        }
        let plain = try miss(.fullSystems), late = try miss(.hardcore)
        XCTAssertEqual(plain.1.lightDelay, (plain.1.state.position - Simulation().shipState.position).length / SensorSuite.speedOfLight, accuracy: 2)
        XCTAssertLessThan(plain.0, 4 * plain.1.uncertainty); XCTAssertGreaterThan(late.stale, 10 * plain.0, "The case must show the effect")
        XCTAssertEqual(late.0, late.stale, accuracy: min(4 * plain.1.uncertainty, late.stale / 2), "Within sensor noise, the fix is old by the time light takes")
        XCTAssertGreaterThan(late.1.uncertainty, plain.1.uncertainty * 3, "The crew is told how stale it is")
    }
    func testTrackingSurvivesHighWarp() {
        let sim = full()
        run(sim, 86_400, warp: 1000)
        XCTAssertGreaterThanOrEqual(sim.systems.tracks.count, 5)
        for t in sim.systems.tracks where t.source == .transponder { let c = sim.systems.contacts.first { $0.id == t.id }!; XCTAssertLessThan((t.state.position - c.state(at: sim.time).position).length, 5000, c.name) }
    }

    // MARK: The milestone

    /// Track a target, hit it and disable it, with identical results on repeat.
    func testTargetIsTrackedHitAndDisabledTheSameEveryTime() throws {
        func encounter() throws -> (String, Int, Set<SimulationEvent>) {
            let sim = full()
            run(sim, 12)
            let id = try XCTUnwrap(drone(sim)?.id)
            sim.issue(.track(id)); sim.issue(.radar(true)); sim.issue(.lidar(true)); sim.issue(.hold(.contact)); run(sim, 25)
            var shots = 0, events = Set(sim.drainEvents())
            while !(sim.systems.contacts.first { $0.id == id }!.isDisabled), shots < 40 {
                if sim.issue(.fire(mount: "spinal")).isApplied || sim.issue(.fire(mount: "dorsal")).isApplied { shots += 1 }
                run(sim, 2); events.formUnion(sim.drainEvents())
            }
            XCTAssertTrue(events.contains(.shotHit(id))); XCTAssertTrue(events.contains(.contactDisabled(id))); XCTAssertLessThan(shots, 40)
            run(sim, 3); XCTAssertTrue(drone(sim)!.isDisabled)
            return (sim.snapshot.digest, shots, events)
        }
        let a = try encounter(), b = try encounter()
        XCTAssertEqual(a.0, b.0); XCTAssertEqual(a.1, b.1); XCTAssertEqual(a.2, b.2)
    }
    func testOnlyDronesMayBeFiredOn() throws {
        let sim = full()
        run(sim, 12)
        let friend = try XCTUnwrap(sim.systems.tracks.first { $0.classification == .crew })
        sim.issue(.track(friend.id))
        for m in WeaponMount.stagedMounts { XCTAssertFalse(sim.issue(.fire(mount: m.id)).isApplied) }
    }

    // MARK: AURELIA-9

    func testAdvisorReadsTheLiveShip() throws {
        func best(_ s: Simulation) -> TacticalAction { BaselineAdvisor().recommend(TacticalSituation(s))[0].action }
        let sim = full()
        hurt(sim, .tanks, to: 0.5); XCTAssertEqual(best(sim), .seal(.tanks))
        for c in best(sim).commands { XCTAssertTrue(sim.issue(c).isApplied) }
        XCTAssertEqual(best(sim), .repair(.tanks))
        for c in best(sim).commands { XCTAssertTrue(sim.issue(c).isApplied) }
        run(sim, 30)
        let id = try XCTUnwrap(drone(sim)?.id)
        XCTAssertEqual(best(sim), .sharpen(track: id))
        for c in best(sim).commands { XCTAssertTrue(sim.issue(c, from: .assistant).isApplied) }
        run(sim, 20); sim.issue(.hold(.contact)); run(sim, 30)
        XCTAssertEqual(best(sim), .engage(track: id, mount: "dorsal"))
        for c in best(sim).commands { XCTAssertTrue(sim.issue(c, from: .assistant).isApplied) }
    }
    func testAdvisorIsRepeatable() {
        let sim = full(); run(sim, 30)
        XCTAssertEqual(BaselineAdvisor().recommend(TacticalSituation(sim)), BaselineAdvisor().recommend(TacticalSituation(sim)))
    }

    // MARK: Speed

    func testAStepStaysInsideItsBudget() {
        let sim = full()
        sim.issue(.radar(true)); run(sim, 5)
        let start = Date()
        for _ in 0..<600 { sim.step(realSeconds: 1 / 60) }
        #if DEBUG
        XCTAssertLessThan(Date().timeIntervalSince(start) / 600, 0.010)
        #else
        XCTAssertLessThan(Date().timeIntervalSince(start) / 600, 0.002)
        #endif
    }
}
