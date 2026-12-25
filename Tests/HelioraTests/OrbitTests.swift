import simd
import XCTest
@testable import HelioraCore

final class OrbitTests: XCTestCase {
    let mu = 398_600.4418
    func testKeplerEquation() {
        for e in [0.0, 0.2, 0.7, 0.97] { for m in stride(from: -3.0, through: 3, by: 0.5) { let E = Kepler.eccentricAnomaly(mean: m, eccentricity: e); XCTAssertEqual(E - e * sin(E), m, accuracy: 1e-10) } }
    }
    func testElementsRoundTrip() {
        for (e, i) in [(0.001, 0.4), (0.3, 1.2), (0.8, 2.6), (1.7, 0.6)] {
            let el = OrbitalElements(semiMajorAxis: e < 1 ? 12_000 : -12_000, eccentricity: e, inclination: i, ascendingNode: 0.8, argumentOfPeriapsis: 1.1, trueAnomaly: 0.6, mu: mu)
            let back = OrbitalElements(state: el.state, mu: mu)
            XCTAssertEqual(back.eccentricity, e, accuracy: 1e-9); XCTAssertEqual(back.inclination, i, accuracy: 1e-9)
            XCTAssertLessThan((back.state.position - el.state.position).length, 1e-5)
        }
    }
    func testPropagationReturnsAfterOnePeriodAndKeepsEnergy() {
        let el = OrbitalElements(semiMajorAxis: 20_000, eccentricity: 0.6, inclination: 0.5, ascendingNode: 1, argumentOfPeriapsis: 2, trueAnomaly: 0.3, mu: mu), s = el.state
        let end = Kepler.propagate(s, mu: mu, seconds: el.period)
        XCTAssertLessThan((end.position - s.position).length, 1e-3)
        func energy(_ s: StateVector) -> Double { s.velocity.dot(s.velocity) / 2 - mu / s.position.length }
        for k in 1...9 { XCTAssertEqual(energy(Kepler.propagate(s, mu: mu, seconds: el.period * Double(k) / 3.7)), energy(s), accuracy: 1e-8) }
    }
    func testHyperbolicPropagationReverses() {
        let s = StateVector(position: [7000, 0, 0], velocity: [0, 14, 2])
        let back = Kepler.propagate(Kepler.propagate(s, mu: mu, seconds: 90_000), mu: mu, seconds: -90_000)
        XCTAssertLessThan((back.position - s.position).length, 1e-2)
    }
    func testLambertRecoversKnownOrbits() throws {
        for e in [0.0, 0.25, 0.6] { for sweep in [0.4, 1.6, 2.9, 4.2, 5.6] {
            let a = OrbitalElements(semiMajorAxis: 15_000, eccentricity: e, inclination: 0.7, ascendingNode: 0.2, argumentOfPeriapsis: 0.9, trueAnomaly: -0.4, mu: mu)
            var b = a
            b.trueAnomaly += sweep
            var seconds = b.meanAnomaly - a.meanAnomaly
            if seconds < 0 { seconds += 2 * .pi }
            seconds /= sqrt(mu / pow(15_000, 3))
            let s = a.state, v = try XCTUnwrap(Kepler.lambert(from: s.position, to: b.state.position, seconds: seconds, mu: mu, normal: s.position.cross(s.velocity)), "e \(e) sweep \(sweep)")
            XCTAssertLessThan((v.departure - s.velocity).length, 1e-4, "e \(e) sweep \(sweep)")
            XCTAssertLessThan((v.arrival - b.state.velocity).length, 1e-4)
        } }
    }
    func testHohmannEarthToMars() {
        let h = HohmannTransfer(from: Astro.au, to: 1.5237 * Astro.au, mu: Catalog.body(.sol).mu)
        XCTAssertEqual(h.departureBurn, 2.94, accuracy: 0.03); XCTAssertEqual(h.arrivalBurn, 2.65, accuracy: 0.03)
        XCTAssertEqual(h.timeOfFlight / Astro.day, 258.9, accuracy: 1.5); XCTAssertEqual(h.phaseAngle.degrees, 44.3, accuracy: 1)
    }
}
