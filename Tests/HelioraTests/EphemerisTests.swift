import simd
import XCTest
@testable import HelioraCore

final class EphemerisTests: XCTestCase {
    func testCatalogIsComplete() {
        XCTAssertEqual(BodyID.planets.count, 8)
        XCTAssertEqual(BodyID.moons.count, 21)
        XCTAssertEqual(Catalog.bodies.count, 1 + 8 + 1 + 21 + 2 + 3)
        for b in Catalog.bodies { XCTAssertGreaterThan(b.radius, 0); XCTAssertGreaterThan(b.mu, 0, b.name); XCTAssertFalse(b.atmosphere.isEmpty); XCTAssertFalse(b.note.isEmpty) }
    }
    func testParentsComeFirst() {
        for b in Catalog.bodies { if let p = b.parent { XCTAssertLessThan(Catalog.position(of: p), Catalog.position(of: b.id)) } }
    }
    func testEarthIsOneUnitFromTheSunAtOrbitalSpeed() {
        for day in stride(from: 0.0, through: 365, by: 30) {
            let s = Ephemeris.state(of: .earth, at: .campaignStart + day * Astro.day)
            XCTAssertEqual(s.position.length / Astro.au, 1, accuracy: 0.018)
            XCTAssertEqual(s.velocity.length, 29.78, accuracy: 0.6)
        }
    }
    func testPlanetsStayInsideTheirApsides() {
        for id in BodyID.planets + [.pluto] {
            let b = Catalog.body(id)
            for k in 0..<12 {
                let r = Ephemeris.state(of: id, at: .campaignStart + b.periodDays * Astro.day * Double(k) / 12).position.length / b.semiMajorAxis
                XCTAssertGreaterThan(r, 1 - b.eccentricity - 0.02, b.name); XCTAssertLessThan(r, 1 + b.eccentricity + 0.02, b.name)
            }
        }
    }
    func testVelocityMatchesFiniteDifference() {
        for id in BodyID.allCases where id != .sol {
            let t = SimulationTime.campaignStart, h = 5.0
            let a = Ephemeris.state(of: id, at: t + -h).position, b = Ephemeris.state(of: id, at: t + h).position, v = Ephemeris.state(of: id, at: t).velocity
            XCTAssertLessThan(((b - a) / (2 * h) - v).length, 2e-3 * max(1, v.length), id.name)
        }
    }
    func testMoonsStayInsideTheirPlanetsSphere() {
        for id in BodyID.moons {
            let b = Catalog.body(id), p = b.parent!, range = (Ephemeris.state(of: id, at: .campaignStart) - Ephemeris.state(of: p, at: .campaignStart)).position.length
            XCTAssertLessThan(range, Ephemeris.sphereOfInfluence[Catalog.position(of: p)], b.name)
        }
    }
    func testDominantBody() {
        let e = EphemerisSnapshot(time: .campaignStart)
        XCTAssertEqual(e.dominantBody(at: e[.earth].position + [7000, 0, 0]), .earth)
        XCTAssertEqual(e.dominantBody(at: e[.moon].position + [0, 2000, 0]), .moon)
        XCTAssertEqual(e.dominantBody(at: [0, 2.2 * Astro.au, 0.4 * Astro.au]), .sol)
    }
    func testCampaignDate() { XCTAssertTrue(SimulationTime.campaignStart.label.contains("12 Jun 2549"), SimulationTime.campaignStart.label) }
    func testBeltIsBetweenMarsAndJupiter() {
        let p = CPUComputeBackend().positions(AsteroidBelt(count: 800).batch, at: 0)
        XCTAssertEqual(p.count, 800)
        for q in p { let r = Double(simd_length(q)); XCTAssertGreaterThan(r, 1.4); XCTAssertLessThan(r, 4.6) }
    }
}
