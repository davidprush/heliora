import HelioraCore
import simd
import XCTest
@testable import HelioraMetal
@testable import HelioraUI

/// The sky of 1.6.0 against numbers from outside the app: textbook places, the axes of the galaxy and the colours of hot bodies.
@MainActor
final class RealSkyTests: XCTestCase {
    private func stars() throws -> StarCatalog { try XCTUnwrap(SkyData.stars) }

    /// J2000 places as printed in star atlases, in hours, minutes and seconds.
    func testTenKnownPlacesAreRight() throws {
        func hms(_ h: Double, _ m: Double, _ s: Double) -> Double { (h + m / 60 + s / 3600) * 15 }
        func dms(_ d: Double, _ m: Double, _ s: Double, south: Bool = false) -> Double { (d + m / 60 + s / 3600) * (south ? -1 : 1) }
        let places: [(String, Double, Double)] = [
            ("Sirius", hms(6, 45, 8.92), dms(16, 42, 58.0, south: true)), ("Vega", hms(18, 36, 56.34), dms(38, 47, 1.3)), ("Polaris", hms(2, 31, 49.09), dms(89, 15, 50.8)),
            ("Betelgeuse", hms(5, 55, 10.31), dms(7, 24, 25.4)), ("Rigel", hms(5, 14, 32.27), dms(8, 12, 5.9, south: true)), ("Alpha Centauri", hms(14, 39, 36.49), dms(60, 50, 2.4, south: true)),
            ("M31", hms(0, 42, 44.3), dms(41, 16, 9)), ("M42", hms(5, 35, 17.3), dms(5, 23, 28, south: true)), ("M45", hms(3, 47, 0), dms(24, 7, 0)), ("LMC", hms(5, 23, 34.6), dms(69, 45, 22, south: true))
        ]
        for (name, ra, dec) in places {
            let d = try XCTUnwrap(DeepSkyObject.find(name)?.direction ?? stars().star(named: name)?.direction, name)
            XCTAssertLessThanOrEqual(SkyFrame.separation(d, SkyFrame.direction(ra: ra, dec: dec)), 0.05, name)
        }
    }

    func testTheFrameTurnsByTheTiltOfTheEarth() {
        XCTAssertEqual(SkyFrame.obliquity, 23.4392911, accuracy: 1e-9)
        // The equinox, the summer solstice, and the poles of the equator and of the ecliptic.
        XCTAssertLessThan((SkyFrame.direction(ra: 0, dec: 0) - Vec3(1, 0, 0)).length, 1e-12)
        XCTAssertLessThan((SkyFrame.direction(ra: 90, dec: 23.4392911) - Vec3(0, 1, 0)).length, 1e-12)
        XCTAssertLessThan((SkyFrame.direction(ra: 270, dec: 90 - 23.4392911) - Vec3(0, 0, 1)).length, 1e-12)
        XCTAssertEqual(SkyFrame.ecliptic(SkyFrame.celestialPole).latitude, 90 - 23.4392911, accuracy: 1e-9)
        for (ra, dec) in [(12.5, -40.0), (200, 77), (359.9, 0.1), (83, -5)] {
            let back = SkyFrame.equatorial(SkyFrame.direction(ra: ra, dec: dec))
            XCTAssertEqual(back.ra, ra, accuracy: 1e-9); XCTAssertEqual(back.dec, dec, accuracy: 1e-9)
        }
    }

    func testTheMilkyWayLiesAtItsGalacticPlaces() {
        let pole = SkyFrame.equatorial(SkyFrame.galacticPole)
        XCTAssertEqual(pole.ra, 192.85948, accuracy: 1e-6); XCTAssertEqual(pole.dec, 27.12825, accuracy: 1e-6)
        // The middle of the galaxy at 17h 45m 37.2s, -28d 56m 10s.
        XCTAssertLessThan(SkyFrame.separation(SkyFrame.direction(galacticLongitude: 0, latitude: 0), SkyFrame.direction(ra: 266.405, dec: -28.9362)), 0.001)
        // The celestial north pole stands at galactic longitude 122.93192.
        let north = SkyFrame.galactic(SkyFrame.celestialPole)
        XCTAssertEqual(north.longitude, 122.93192, accuracy: 1e-6); XCTAssertEqual(north.latitude, 27.12825, accuracy: 1e-6)
        // Deneb stands beside the plane at longitude 84.28, latitude +2.00.
        let deneb = SkyFrame.galactic(SkyFrame.direction(ra: 310.35798, dec: 45.28034))
        XCTAssertEqual(deneb.longitude, 84.28, accuracy: 0.02); XCTAssertEqual(deneb.latitude, 2.00, accuracy: 0.02)
    }

    func testTheCatalogueIsWholeAndSound() throws {
        let s = try stars()
        XCTAssertGreaterThan(s.stars.count, 15_000); XCTAssertGreaterThan(s.stars.filter { $0.magnitude <= 6.5 }.count, 8_000)
        XCTAssertEqual(s.stars.map(\.magnitude), s.stars.map(\.magnitude).sorted(), "The brightest comes first")
        XCTAssertEqual(s.stars.first, s.star(named: "Sirius"))
        for x in s.stars { XCTAssertTrue((0..<360).contains(x.ra) && abs(x.dec) <= 90 && x.magnitude >= -1.5 && x.magnitude <= 7.0 && x.colorIndex > -0.6 && x.colorIndex < 6.5) }
        // Every constellation has a figure, and every joint of every figure is a star of the catalogue.
        XCTAssertEqual(SkyData.constellations.count, 88); XCTAssertEqual(Set(SkyData.constellations.map(\.id)).count, 88)
        for c in SkyData.constellations { XCTAssertFalse(c.links.isEmpty, c.name); for hr in Set(c.chains.joined()) { XCTAssertNotNil(s.star(hr: hr), "\(c.name) HR \(hr)") } }
        XCTAssertThrowsError(try StarCatalog(data: Data([1, 2, 3])))
    }

    func testStarsHaveTheColourOfTheirHeat() throws {
        let s = try stars(), sirius = try XCTUnwrap(s.star(named: "Sirius")), betelgeuse = try XCTUnwrap(s.star(named: "Betelgeuse"))
        var sunlike = sirius; sunlike.colorIndex = 0.65
        XCTAssertEqual(sirius.temperature, 9940, accuracy: 400); XCTAssertEqual(betelgeuse.temperature, 3500, accuracy: 300); XCTAssertEqual(sunlike.temperature, 5780, accuracy: 120)
        let hot = SkyData.blackbody(20_000), sun = SkyData.blackbody(6500), cool = SkyData.blackbody(3500)
        XCTAssertGreaterThan(hot.z, hot.x * 1.3); XCTAssertGreaterThan(cool.x, cool.z * 2.5)
        XCTAssertEqual(sun.x, 1, accuracy: 0.12); XCTAssertEqual(sun.y, 1, accuracy: 0.12); XCTAssertEqual(sun.z, 1, accuracy: 0.12)
    }

    func testDeepSkyObjectsCarryTheirData() throws {
        for id in ["M31", "M42", "M45", "LMC", "SMC", "M13", "M51", "NGC 5139", "M8", "M1"] {
            let o = try XCTUnwrap(DeepSkyObject.find(id), id)
            XCTAssertGreaterThan(o.major, 0); XCTAssertLessThanOrEqual(o.minor, o.major); XCTAssertGreaterThan(o.lightYears, 0); XCTAssertFalse(o.constellation.isEmpty); XCTAssertFalse(o.type.isEmpty)
            XCTAssertEqual(o.axes.long.dot(o.direction), 0, accuracy: 1e-9); XCTAssertEqual(o.axes.long.length, 1, accuracy: 1e-9); XCTAssertEqual(o.axes.long.dot(o.axes.short), 0, accuracy: 1e-9)
        }
        XCTAssertEqual(try XCTUnwrap(DeepSkyObject.find("M31")).lightYears, 2.5e6, accuracy: 0.1e6)
        XCTAssertEqual(Set(DeepSkyObject.all.map(\.id)).count, DeepSkyObject.all.count)
        XCTAssertEqual(SkyGroups.deep.reduce(0) { $0 + $1.members.count }, DeepSkyObject.all.count)
        // The long axis of Andromeda points 35 degrees east of north.
        let m = try XCTUnwrap(DeepSkyObject.find("M31")), east = SkyFrame.celestialPole.cross(m.direction).normalizedOrZero, north = m.direction.cross(east)
        XCTAssertEqual(abs(atan2(m.axes.long.dot(east), m.axes.long.dot(north)).degrees), 35, accuracy: 3)
    }

    /// The projected middle of each object, through the same matrix as the shaders.
    func testTheShaderPutsThemWhereTheyBelong() throws {
        let builder = SceneBuilder()
        for o in DeepSkyObject.all {
            let scene = builder.telescope(deepSky: o, power: .fitting(arcseconds: o.major * 60, share: 0.72), size: [452, 290], options: RenderOptions(), clock: 0), p = scene.drawnPoint(o.direction)
            XCTAssertTrue(scene.holds(o), o.id); XCTAssertEqual(p.x, 0.5, accuracy: 0.002, o.id); XCTAssertEqual(p.y, 0.5, accuracy: 0.002, o.id)
        }
    }

    func testSwitchesAddLinesAndNamesAndAreKept() throws {
        let m = AppModel(still: true), size = SIMD2<Float>(1280, 800)
        m.tab = .flight; m.sky = .none
        let bare = m.deckScene(size)
        for only in [SkyOverlays(constellations: true), SkyOverlays(equatorial: true), SkyOverlays(ecliptic: true)] {
            m.sky = only
            XCTAssertGreaterThan(m.deckScene(size).skyLineCount, bare.skyLineCount); XCTAssertEqual(m.settings.sky, only)
            let kept = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(m.settings))
            XCTAssertEqual(kept.sky, only)
        }
        m.sky = .none
        XCTAssertEqual(m.deckScene(size).skyLineCount, bare.skyLineCount)
        // Settings of earlier versions have no word on the sky.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(m.settings)) as? [String: Any]); old["sky"] = nil
        XCTAssertTrue(try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old)).sky.isEmpty)
        // The orrery shows them too.
        m.sky = .all
        XCTAssertGreaterThan(SceneBuilder().orrery(m.simulation, rig: .orrery, focus: .sol, size: size, options: m.options, clock: 0).labels.filter { $0.style == .constellation }.count, 0)
    }

    func testTheTelescopeLooksAtDeepSkyAndBack() {
        let m = AppModel(still: true), target = m.simulation.target, before = m.simulation.saved
        for o in DeepSkyObject.all { m.turnTelescope(to: o.id); XCTAssertEqual(m.deepSkyView?.object.id, o.id); XCTAssertEqual(m.deepSkyView?.isDrawn, true) }
        let fitted = m.telescope(for: DeepSkyObject.all.last!).magnification
        m.zoomTelescope(2); XCTAssertEqual(m.telescope(for: DeepSkyObject.all.last!).magnification, min(fitted * 2, Telescope(magnification: 1e9).magnification), accuracy: 1e-6)
        XCTAssertEqual(m.simulation.saved, before, "Looking around does not touch the flight")
        m.turnTelescope(to: nil)
        XCTAssertNil(m.deepSkyView); XCTAssertEqual(m.simulation.target, target)
    }

    func testWorldsHideTheSkyBehindThem() throws {
        let m = AppModel(still: true), earth = m.simulation.ephemeris[.earth].position - m.simulation.shipState.position
        let hidden = DeepSkyObject.all.filter { acos($0.direction.dot(earth.normalizedOrZero)) < asin(6300 / earth.length) }
        for o in hidden { XCTAssertEqual(m.blocker(of: o), .earth, o.id) }
        XCTAssertFalse(hidden.isEmpty); XCTAssertTrue(DeepSkyObject.all.contains { m.blocker(of: $0) == nil })
    }

    func testObservatoryPresetsGiveTheFlightBack() {
        let m = AppModel(still: true)
        m.tab = .flight; m.sky = SkyOverlays(ecliptic: true)
        let flight = m.simulation.saved, digest = m.simulation.snapshot.digest
        for p in ExplorationPreset.allCases where p.isObservatory {
            m.explore(p)
            XCTAssertEqual(m.deck, .preset(p)); XCTAssertEqual(m.sky, p.sky)
            for i in p.views.indices { m.chooseView(i); for _ in 0..<5 { m.playDeck(1.0 / 60) }; XCTAssertFalse(m.deckScene([1280, 800]).labels.contains { $0.point.x.isNaN }) }
            m.sky = .all; m.flyFromHere()
            XCTAssertEqual(m.deck, .preset(p), "The observatory has no ship to fly")
            m.returnToFlight()
            XCTAssertEqual(m.deck, .flight); XCTAssertEqual(m.simulation.saved, flight); XCTAssertEqual(m.simulation.snapshot.digest, digest); XCTAssertEqual(m.sky, SkyOverlays(ecliptic: true))
        }
        XCTAssertFalse(m.simulation.systems.rules.hasSystems)
    }

    func testABrightWorldHidesTheMilkyWay() {
        let sim = Simulation(), far = SceneBuilder().openSky(CameraPose(position: .zero, forward: [1, 0, 0], up: [0, 0, 1], fieldOfView: 45, near: 0.002), size: [1280, 800], options: RenderOptions())
        XCTAssertEqual(far.frame.sky.x, 0, "Nothing outshines the sky in deep space")
        XCTAssertGreaterThan(SceneBuilder().closeUp(.earth, at: sim.time, phase: 20, fill: 0.8, size: [1280, 800], options: RenderOptions(), clock: 0).frame.sky.x, 0.3)
    }
}
