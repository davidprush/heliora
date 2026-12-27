import HelioraCore
import HelioraInput
import HelioraMetal
import simd
import XCTest
@testable import HelioraUI

final class ExploreTests: XCTestCase {
    private func dormant(_ m: AppModel, _ line: UInt = #line) {
        for s in [m.simulation, m.stage] {
            XCTAssertEqual(s.systems.rules, .freeFlight, line: line); XCTAssertFalse(s.systems.rules.hasSystems, line: line); XCTAssertTrue(s.extensions.extensions.isEmpty, line: line); XCTAssertTrue(s.systems.tracks.isEmpty, line: line)
        }
        XCTAssertTrue(m.telemetry.now.contacts.isEmpty, line: line); XCTAssertNil(m.telemetry.now.advice, line: line)
    }

    // MARK: Showcase

    func testShowcaseGivesTheFlightBackUntouched() {
        let m = AppModel(still: true)
        m.simulation.issue(.place(.mars, altitude: 900)); m.simulation.issue(.warp(100)); m.simulation.issue(.throttle(0.4)); m.setHold(.retrograde)
        let before = m.simulation.snapshot, camera = m.flightCamera
        m.startShowcase()
        XCTAssertTrue(m.isTouring); XCTAssertEqual(m.stage.time - before.time, 0, accuracy: 1e-6, "Starts at the crew's own moment")
        for _ in 0..<900 { m.playDeck(1 / 20) }
        XCTAssertGreaterThan(m.stage.time - before.time, 86400); dormant(m)
        m.returnToFlight()
        XCTAssertEqual(m.deck, .flight); XCTAssertEqual(m.simulation.snapshot, before); XCTAssertEqual(m.flightCamera, camera); XCTAssertTrue(m.active === m.simulation)
    }
    func testShowcaseOpensOnTheCrewsPicture() throws {
        let m = AppModel(still: true), pose = SceneBuilder.flightPose(m.flightCamera, simulation: m.simulation), ship = m.simulation.shipState.position
        m.startShowcase()
        let p = try XCTUnwrap(m.stagePose)
        XCTAssertLessThan((p.position - pose.position).length, 1e-3); XCTAssertGreaterThan(p.forward.dot(pose.forward), 1 - 1e-9); XCTAssertGreaterThan(p.up.dot(pose.up), 1 - 1e-9); XCTAssertEqual(p.fieldOfView, pose.fieldOfView)
        XCTAssertLessThan((m.stage.shipState.position - ship).length, 1e-3)
    }
    func testShowcaseKeys() {
        let m = AppModel(still: true)
        XCTAssertTrue(m.performOnDeck(.nextStop), "Arrow keys never reach the flight"); XCTAssertEqual(m.deck, .flight)
        m.perform(.showcase); XCTAssertTrue(m.isTouring); XCTAssertEqual(m.tourStop, 0)
        m.perform(.nextStop); m.perform(.nextTarget); XCTAssertEqual(m.tourStop, 2)
        m.perform(.previousStop); XCTAssertEqual(m.tourStop, 1)
        m.perform(.pause); let held = m.tourElapsed; m.playDeck(5); XCTAssertEqual(m.tourElapsed, held); XCTAssertTrue(m.explore.tour.isPaused)
        m.perform(.toggleSAS); m.playDeck(1); XCTAssertEqual(m.tourElapsed, held + 1, accuracy: 1e-9)
        let hold = m.simulation.hold, throttle = m.simulation.ship.throttle
        m.perform(.fullThrottle); m.perform(.retrograde); XCTAssertEqual(m.simulation.hold, hold); XCTAssertEqual(m.simulation.ship.throttle, throttle)
        m.goToStop(5); XCTAssertEqual(m.tourStop, 5)
        m.perform(.leaveScene); XCTAssertEqual(m.deck, .flight)
        // Another page pauses the tour.
        m.startShowcase(); m.tab = .settings; XCTAssertTrue(m.isTourPaused); XCTAssertTrue(m.active === m.simulation); m.tab = .flight; XCTAssertTrue(m.isTouring)
    }
    func testSinglePassEndsInFreeFlight() {
        let m = AppModel(still: true)
        if m.settings.loopsTour { m.toggleTourLoop() }
        m.startShowcase()
        for _ in 0..<800 where m.isTouring { m.playDeck(1) }
        XCTAssertEqual(m.deck, .flight)
        m.toggleTourLoop(); m.startShowcase(); for _ in 0..<800 { m.playDeck(1) }; XCTAssertTrue(m.isTouring)
    }
    func testCardNumbers() {
        for stop in ShowcaseTour.standard.stops.indices {
            let m = AppModel(still: true)
            m.holdShowcase(stop: stop, share: 0.5)
            let c = m.explore.tour
            XCTAssertEqual(c.stop, stop); XCTAssertEqual(c.total, 9); XCTAssertEqual(c.facts.count, 4); XCTAssertEqual(c.marks.count, 9); XCTAssertEqual(c.marks.last!.upperBound, 1, accuracy: 1e-9); XCTAssertEqual(c.elapsed + c.remaining, ShowcaseTour.standard.duration, accuracy: 1e-9)
            XCTAssertFalse(c.caption.isEmpty); XCTAssertFalse(c.facts.contains { $0.value.contains("nan") || $0.value.contains("∞") }, "\(c.facts)")
            dormant(m)
        }
    }

    // MARK: Presets

    func testEveryPresetOpensAndCloses() {
        let m = AppModel(still: true), before = m.simulation.snapshot
        for p in ExplorationPreset.allCases {
            m.explore(p)
            XCTAssertEqual(m.deck, .preset(p)); XCTAssertEqual(m.science, p.overlays); XCTAssertEqual(m.stage.target, p.target); XCTAssertLessThan(abs(m.stage.time - p.date), 1); XCTAssertEqual(m.stage.requestedWarp, p.warp, p.title)
            XCTAssertFalse(m.explore.science.facts.isEmpty); XCTAssertFalse(m.explore.science.facts.contains { $0.value.contains("nan") }, p.title)
            for v in 0..<max(1, p.views.count) { m.chooseView(v); if let pose = m.stagePose { XCTAssertTrue(pose.position.length.isFinite && pose.forward.length > 0.99) } }
            let t = m.stage.time
            for _ in 0..<60 { m.playDeck(1 / 60) }
            if p == .transferSweep { XCTAssertGreaterThan(m.stage.time, t) } else { XCTAssertEqual(m.stage.time - t, p.warp, accuracy: p.warp * 0.05, p.title) }
            m.perform(.pause); let held = m.stage.time; m.playDeck(0.5); XCTAssertEqual(m.stage.time, held); m.perform(.pause)
            if p.stage != .surface, !p.isShowpiece { m.perform(.warpUp); XCTAssertGreaterThan(m.stage.requestedWarp, p.warp) }
            dormant(m)
        }
        XCTAssertTrue(m.settings.science.isEmpty, "A preset leaves the crew's choice of overlays alone")
        m.returnToFlight(); XCTAssertEqual(m.simulation.snapshot, before); XCTAssertTrue(m.science.isEmpty)
    }
    func testFlyFromHere() {
        let m = AppModel(still: true)
        m.explore(.saturnRings); m.flyFromHere()
        XCTAssertEqual(m.deck, .flight); XCTAssertEqual(m.simulation.ship.reference, .saturn); XCTAssertLessThan(abs(m.simulation.time - ExplorationPreset.saturnRings.date), 1); XCTAssertTrue(m.simulation.orbit.isBound)
        m.explore(.kraken); m.flyFromHere(); XCTAssertEqual(m.simulation.ship.reference, .titan); XCTAssertLessThan(m.simulation.altitude, 60)
        m.holdShowcase(stop: 2); m.flyFromHere(); XCTAssertEqual(m.simulation.ship.reference, .mars)
        dormant(m)
    }
    func testObserverMouse() throws {
        let m = AppModel(still: true)
        m.explore(.eclipse)
        let a = try XCTUnwrap(m.currentShot)
        m.dragDeck(40, 10); XCTAssertNotEqual(m.currentShot?.place, a.place); m.zoomDeck(1.5); XCTAssertEqual(m.currentShot!.distance, a.distance * 1.5, accuracy: 1)
        let flight = m.flightCamera; m.returnToFlight(); XCTAssertEqual(m.flightCamera, flight); m.dragDeck(40, 0); XCTAssertNotEqual(m.flightCamera, flight)
    }

    // MARK: Overlays and settings

    func testOverlaysReachThePictureAndTheCards() {
        let m = AppModel(still: true)
        XCTAssertEqual(m.sceneOverlays(), SceneOverlays())
        m.science = .all
        XCTAssertEqual(m.sceneOverlays(), SceneOverlays(points: true, orbitOf: m.scienceSubject, shadowsOf: .earth, forces: true))
        XCTAssertNotNil(m.explore.science.forces)
        let now = m.explore.science
        XCTAssertNotNil(now.orbit); XCTAssertNotNil(now.shadow); XCTAssertEqual(now.points.count, 7); XCTAssertGreaterThan(now.barRange, 0); XCTAssertTrue(now.points.allSatisfy { $0.range.isFinite && $0.range > 0 })
        let l1 = now.points.first { $0.id == .earthSunL1 }!; XCTAssertEqual(l1.range, 1.5e6, accuracy: 6e4)
        let labels = m.deckScene([2560, 1600]).labels.filter { $0.style == .lagrange }
        XCTAssertTrue(labels.allSatisfy { $0.text.contains("stable") && ($0.text.contains("km") || $0.text.contains("AU")) }, "\(labels.map(\.text))")
        m.science = .none; XCTAssertEqual(m.sceneOverlays(), SceneOverlays())
        m.explore(.galilean); XCTAssertEqual(m.explore.science.orbit?.name, "Io"); XCTAssertEqual(m.explore.science.angles.count, 3); XCTAssertEqual(m.sceneOverlays().shadowsOf, .jupiter)
    }
    func testOverlayPictureShowsTheRightNames() {
        let m = AppModel(still: true)
        m.explore(.saturnRings)
        let names = Set(m.deckScene([2560, 1600]).labels.map(\.text)); for n in ["Cassini Division", "B ring", "A ring"] { XCTAssertTrue(names.contains(n), "\(names)") }
        m.explore(.lagrange)
        let points = m.deckScene([2560, 1600]).labels.filter { $0.style == .lagrange }.map(\.text); XCTAssertTrue(points.contains("L4 · stable") && points.contains("L1 · unstable"), "\(points)")
    }
    func testSettingsKeepOverlaysAndOldSettingsOpen() throws {
        var s = AppSettings(); s.science = ScienceOverlays(orbit: true, scale: true); s.loopsTour = false
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), s)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]); old["science"] = nil; old["loopsTour"] = nil
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(read.science.isEmpty); XCTAssertTrue(read.loopsTour)
    }
    func testSceneKeysOnlyActInScenes() {
        let map = KeyMap()
        XCTAssertEqual(map.pressed[124], .nextStop); XCTAssertEqual(map.pressed[123], .previousStop); XCTAssertEqual(map.pressed[53], .leaveScene)
        XCTAssertEqual(ControlAction.allCases.filter(\.isForScenes), [.nextStop, .previousStop, .leaveScene]); XCTAssertTrue(Set(map.held.keys).isDisjoint(with: map.pressed.keys))
    }
}
