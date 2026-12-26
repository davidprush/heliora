@testable import HelioraCore
@testable import HelioraMetal
@testable import HelioraUI
import XCTest

/// The orbit presets, their overlay and the settings behind it.
final class PerturbationViewTests: XCTestCase {
    func testOldSettingsKeepEverythingAndGainTheBulge() throws {
        var s = AppSettings(); s.appearance = .light; s.science = ScienceOverlays(orbit: true); s.forces = Perturbations(oblateness: false, sunlight: true, ship: CraftSurface(areaToMass: 3, reflectivity: 1.7))
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s)
        // A file from 1.4.0 has neither key.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any]), science = try XCTUnwrap(old["science"] as? [String: Any])
        old["forces"] = nil; science["forces"] = nil; old["science"] = science
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(back.appearance, .light); XCTAssertTrue(back.science.orbit); XCTAssertFalse(back.science.forces); XCTAssertEqual(back.forces, .standard)
        XCTAssertTrue(back.forces.oblateness); XCTAssertFalse(back.forces.sunlight)
    }
    func testSwitchesAndSurfacesReachTheShip() {
        let m = AppModel(still: true)
        XCTAssertEqual(m.simulation.perturbations, .standard)
        m.forces.sunlight = true; m.forces.probe.areaToMass = 12
        XCTAssertEqual(m.settings.forces, m.forces)
        XCTAssertEqual(m.simulation.perturbations.probe.areaToMass, 12)
        m.forces.ship.reflectivity = 5; XCTAssertEqual(m.forces.ship.reflectivity, Perturbations.meridian.reflectivity)
        m.newFlight(); XCTAssertTrue(m.simulation.perturbations.sunlight)
    }
    func testOrbitPresetsFlyAndLeaveTheCrewAlone() throws {
        let m = AppModel(still: true), before = m.simulation.saved, own = m.settings.forces
        for p in [ExplorationPreset.sunSynchronous, .molniya, .solarSail] {
            XCTAssertEqual(p.stage, .orbit); XCTAssertEqual(p.seats.count, 3); XCTAssertTrue(p.overlays.forces)
            m.explore(p)
            XCTAssertEqual(m.stage.perturbations, p.perturbations); XCTAssertFalse(m.stage.systems.rules.hasSystems)
            let start = m.stage.time
            m.playDeck(1.0 / 60); XCTAssertEqual(m.stage.time - start, p.warp / 60, accuracy: 0.01)
            XCTAssertNil(m.flownRates)
            m.lapse(days: 10)
            XCTAssertEqual((m.stage.time - start) / 86_400, 10, accuracy: 0.01)
            let r = try XCTUnwrap(m.flownRates), facts = m.explore.science.facts
            switch p {
            case .sunSynchronous: XCTAssertEqual(r.node, 0.9856, accuracy: 0.01)
            case .molniya: XCTAssertEqual(r.apsis, 0, accuracy: 0.03)
            default: XCTAssertGreaterThan(try XCTUnwrap(m.explore.science.probe?.telemetry.drift), 500)
            }
            XCTAssertGreaterThanOrEqual(facts.count, 6); XCTAssertNotNil(m.explore.science.forces)
            for seat in 0..<3 { m.chooseView(seat); XCTAssertEqual(m.run.rig.preset, seat == 2 ? .chase : .map); let s = m.deckScene([1280, 800]); XCTAssertEqual(s.labels.contains { $0.id == "force-sun" || $0.id == "force-bulge" }, seat < 2, p.title); XCTAssertFalse(s.labels.contains { $0.style == .station }) }
            m.science = .all; XCTAssertEqual(m.explore.science.orbit?.host, .earth); XCTAssertEqual(m.explore.science.orbit?.name, "Ship"); XCTAssertNil(m.sceneOverlays().orbitOf)
            m.dragDeck(20, 10); m.zoomDeck(1.1)
            // A change on the card belongs to the preset, not to the crew.
            m.forces.sunlight.toggle(); XCTAssertNotEqual(m.stage.perturbations, p.perturbations); XCTAssertEqual(m.settings.forces, own)
        }
        m.returnToFlight(); XCTAssertEqual(m.simulation.saved, before)
    }
    func testFlyFromAnOrbitPreset() throws {
        let m = AppModel(still: true); m.explore(.solarSail); m.lapse(days: 1); let orbit = m.stage.ship.local
        m.flyFromHere()
        XCTAssertEqual(m.deck, .flight); XCTAssertEqual(m.simulation.ship.local, orbit); XCTAssertEqual(m.simulation.perturbations, ExplorationPreset.solarSail.perturbations); XCTAssertEqual(m.simulation.fleet?.probes.count, 1); XCTAssertNotNil(m.simulation.fleet?.probes.first?.twin)
    }
    func testForecastIsKeptWhileTheBulgePulls() {
        let b = SceneBuilder(), sim = Simulation(); sim.issue(.perturbations(.standard)); sim.issue(.plan(ManeuverNode(time: sim.time + 3000, prograde: 0.4)))
        let first = b.forecast(for: sim); sim.advance(by: 1.0 / 60)
        XCTAssertEqual(b.forecast(for: sim)?.path, first?.path)
    }
}
