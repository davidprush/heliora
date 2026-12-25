import simd
import XCTest
@testable import HelioraUI
@testable import HelioraCore
@testable import HelioraInput
@testable import HelioraMetal

final class AppModelTests: XCTestCase {
    func testStillModelStaysOnTheCPU() { let m = AppModel(still: true); XCTAssertEqual(m.computeName, CPUComputeBackend().name); XCTAssertNil(m.problem); m.start(); XCTAssertEqual(m.soundStatus, "Off") }
    func testActions() {
        let m = AppModel(still: true)
        m.perform(.fullThrottle); XCTAssertEqual(m.simulation.ship.throttle, 1)
        m.perform(.cutThrottle); XCTAssertEqual(m.simulation.ship.throttle, 0)
        m.perform(.warpUp); XCTAssertEqual(m.simulation.requestedWarp, 5); m.perform(.warpDown); XCTAssertEqual(m.simulation.requestedWarp, 1)
        m.perform(.pause); XCTAssertTrue(m.simulation.isPaused); m.perform(.pause)
        m.perform(.retrograde); XCTAssertEqual(m.simulation.hold, .retrograde)
        let first = m.simulation.target
        m.perform(.nextTarget); XCTAssertNotEqual(m.simulation.target, first); m.perform(.previousTarget); XCTAssertEqual(m.simulation.target, first)
        for _ in CameraPreset.allCases { m.perform(.cycleCamera) }
        XCTAssertEqual(m.flightCamera.preset, .chase)
        m.perform(.beginTransfer); XCTAssertNotNil(m.simulation.transfer); m.cancelTransfer(); XCTAssertNil(m.simulation.transfer)
        for a in ControlAction.allCases { m.perform(a) }
    }
    func testPlannerStagesABurn() {
        let m = AppModel(still: true)
        m.showPlan(from: .earth, to: .mars)
        XCTAssertNotNil(m.planner.plan); XCTAssertNotNil(m.planner.alternative); XCTAssertNotNil(m.simulation.node)
        m.choose(.torch); XCTAssertEqual(m.planner.plan?.kind, .torch)
        m.clearNode(); XCTAssertNil(m.simulation.node)
        m.planner.prograde = 0.2; m.updateNode(); XCTAssertEqual(m.simulation.node?.deltaV ?? 0, 0.2, accuracy: 1e-12)
        m.planner.destination = .earth; m.solveTransfer(); XCTAssertNil(m.planner.plan)
    }
    func testVisitAndNewFlight() { let m = AppModel(still: true); for id in BodyID.allCases { m.visit(id); XCTAssertTrue(m.simulation.orbit.isBound, id.name) }; m.newFlight(); XCTAssertEqual(m.simulation.ship.reference, .earth); XCTAssertEqual(m.simulation.altitude, 412, accuracy: 1) }
    func testSettingsRoundTrip() throws {
        var s = AppSettings()
        s.appearance = .light; s.graphics.samples = 2; s.audio.mode = .vacuum; s.controls.deadzone = 0.3
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s)
    }

    // MARK: Free Flight

    func testNewFlightsAreFreeFlightWithNothingToFight() {
        let m = AppModel(still: true)
        m.newFlight(.fullSystems); m.simulation.issue(.launchDrone); m.newFlight()
        XCTAssertEqual(m.simulation.systems.rules, .freeFlight); XCTAssertFalse(m.simulation.systems.rules.hasSystems)
        XCTAssertTrue(m.simulation.systems.contacts.isEmpty); XCTAssertTrue(m.simulation.systems.tracks.isEmpty)
        let before = m.simulation.systems
        for a in [ControlAction.toggleRadar, .toggleRadiators, .nextContact, .faceContact, .fire, .takeAdvice] { m.perform(a) }
        XCTAssertEqual(m.simulation.systems, before); XCTAssertNotEqual(m.simulation.hold, .contact)
        for _ in 0..<600 { m.simulation.step(realSeconds: 1 / 60) }
        XCTAssertTrue(m.simulation.systems.contacts.isEmpty); XCTAssertEqual(m.simulation.extensions.extensions.count, 0)
        XCTAssertFalse(m.options.showSwarm)
    }
    func testSceneInFreeFlightHasNoCombatOrStagingMarks() throws {
        let m = AppModel(still: true)
        m.newFlight()
        let labels = try XCTUnwrap(m.flightScene([800, 500], 0)).labels + XCTUnwrap(m.orreryScene([800, 500], 0, plan: false)).labels
        XCTAssertFalse(labels.isEmpty)
        XCTAssertFalse(labels.contains { l in l.style == .contact || l.style == .hostile || l.style == .swarm || l.contact != nil })
    }
    func testOldSavesOpenInFreeFlightAndKeepACopy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), url = folder.appendingPathComponent("flight.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = Simulation()
        source.issue(.newFlight(.fullSystems)); source.issue(.launchDrone); source.step(realSeconds: 1 / 60)
        var save = source.saved
        let data = try JSONEncoder().encode(save), m = AppModel(still: true)
        m.settings.hasMovedToFreeFlight = false
        m.resume(save, data: data, at: url)
        XCTAssertEqual(m.simulation.systems.rules, .freeFlight); XCTAssertTrue(m.simulation.systems.contacts.isEmpty); XCTAssertEqual(m.simulation.ship.local, save.ship.local)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("flight-2.0.0-m1.json")), data)
        // Someone who turns systems on afterwards keeps them.
        m.settings.hasMovedToFreeFlight = true
        m.resume(save, data: data, at: url); XCTAssertEqual(m.simulation.systems.rules, .fullSystems)
        save.systems = nil
        m.resume(save, data: data, at: url); XCTAssertEqual(m.simulation.systems.rules, .freeFlight)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("flight-1.0.0.json").path))
    }
    func testSettingsFromEarlierVersionsStillOpen() throws {
        var s = AppSettings()
        s.appearance = .dark; s.graphics.samples = 2
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any]), graphics = try XCTUnwrap(old["graphics"] as? [String: Any])
        graphics["showEffects"] = nil; old["graphics"] = graphics; old["hasMovedToFreeFlight"] = nil
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(read.appearance, .dark); XCTAssertEqual(read.graphics.samples, 2); XCTAssertTrue(read.graphics.showEffects); XCTAssertFalse(read.hasMovedToFreeFlight)
    }

    // MARK: Catalog, events and telescope

    func testEveryCatalogEntryHasLiveNumbers() throws {
        let m = AppModel(still: true)
        m.sync()
        for k in 0..<SkyGroups.count { for o in SkyGroups.members(k) {
            let s = m.telemetry.now.sees(o)
            XCTAssertGreaterThan(s.range, 0, o.name); XCTAssertEqual(s.lightTime, s.range / 299_792.458, accuracy: s.range * 1e-9, o.name)
            if o == .body(.sol) { XCTAssertNil(s.phase) } else { XCTAssertTrue((0...Double.pi).contains(try XCTUnwrap(s.phase)), o.name) }
        } }
    }
    func testVisitingLagrangePoints() {
        for id in LagrangeID.allCases {
            let m = AppModel(still: true)
            m.visit(id)
            let at = LagrangePoints.state(of: id, in: m.simulation.ephemeris)
            XCTAssertLessThan((m.simulation.shipState.position - at.position).length, 1000, id.name); XCTAssertLessThan((m.simulation.shipState.velocity - at.velocity).length, 0.01, id.name)
            XCTAssertEqual(m.pickedPoint, id)
        }
    }
    func testWatchingAnEclipsePutsTheShadowOnTheBody() throws {
        let m = AppModel(still: true)
        m.refreshEvents()
        for kind in [SkyEvent.Kind.lunarEclipse, .solarEclipse, .shadowTransit] {
            let e = try XCTUnwrap(m.events.first { $0.kind == kind })
            m.newFlight(); m.watch(e); m.sync()
            XCTAssertEqual(m.simulation.time - e.time, -240, accuracy: 1); XCTAssertEqual(m.simulation.ship.reference, e.body); XCTAssertEqual(m.tab, .flight)
            XCTAssertEqual(m.telemetry.now.shadow?.body, e.body); XCTAssertEqual(m.telemetry.now.shadow?.occluder, e.other)
        }
    }
    func testTelescopeFitsAndZooms() {
        let m = AppModel(still: true)
        m.setTarget(.saturn)
        let fitted = m.telescope(for: .saturn).magnification
        XCTAssertGreaterThan(fitted, 500)
        m.zoomTelescope(2); XCTAssertEqual(m.telescope(for: .saturn).magnification, fitted * 2, accuracy: fitted * 0.01)
        for _ in 0..<30 { m.zoomTelescope(2) }
        XCTAssertLessThanOrEqual(m.telescope(for: .saturn).magnification, 20_000)
        m.setTarget(.mars); XCTAssertNil(m.telescopePower)
    }
}
