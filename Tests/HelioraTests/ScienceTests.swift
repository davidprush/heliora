import simd
import XCTest
@testable import HelioraCore

final class ScienceTests: XCTestCase {
    private let start = SimulationTime.campaignStart

    // MARK: Orbits

    func testBodyOrbitsAgreeWithTheirMotion() throws {
        let sky = EphemerisSnapshot(time: start)
        XCTAssertNil(OrbitReadout(.sol, in: sky))
        for id in BodyID.allCases where id != .sol {
            let o = try XCTUnwrap(OrbitReadout(id, in: sky)), el = OrbitalElements(state: sky[id] - sky[o.host], mu: Catalog.body(o.host).mu + Catalog.body(id).mu)
            XCTAssertEqual(el.semiMajorAxis / o.semiMajorAxis, 1, accuracy: 0.03, id.name); XCTAssertEqual(el.eccentricity, o.eccentricity, accuracy: 0.03, id.name)
            XCTAssertEqual(el.period / o.period, 1, accuracy: 0.05, id.name)
            XCTAssertTrue(o.hostDistance > o.periapsis * 0.97 && o.hostDistance < o.apoapsis * 1.03, id.name)
            XCTAssertEqual(o.periapsis + o.apoapsis, 2 * o.semiMajorAxis, accuracy: 1e-6 * o.semiMajorAxis)
        }
        let earth = try XCTUnwrap(OrbitReadout(.earth, in: sky))
        XCTAssertEqual(earth.semiMajorAxis / Astro.au, 1, accuracy: 0.001); XCTAssertEqual(earth.period / Astro.day, 365.25, accuracy: 0.1); XCTAssertEqual(earth.speed, 29.8, accuracy: 0.6)
    }
    func testShipOrbitReadout() {
        let sky = EphemerisSnapshot(time: start), r = 6771.0, v = (Catalog.body(.earth).mu / r).squareRoot()
        let round = OrbitReadout(ship: StateVector(position: [r, 0, 0], velocity: [0, v, 0]), around: .earth, in: sky)
        XCTAssertEqual(round.semiMajorAxis, r, accuracy: 0.01); XCTAssertEqual(round.eccentricity, 0, accuracy: 1e-6); XCTAssertEqual(round.period, 5545, accuracy: 10); XCTAssertEqual(round.inclination, 0, accuracy: 1e-9)
        XCTAssertEqual(round.speed, v, accuracy: 1e-9); XCTAssertEqual(round.hostDistance, r)
        let open = OrbitReadout(ship: StateVector(position: [r, 0, 0], velocity: [0, v * 1.6, 0]), around: .earth, in: sky)
        XCTAssertGreaterThan(open.eccentricity, 1); XCTAssertEqual(open.period, .infinity); XCTAssertEqual(open.apoapsis, .infinity); XCTAssertEqual(open.periapsis, r, accuracy: 0.01)
    }

    // MARK: Shadows

    func testUmbraConeLength() {
        XCTAssertEqual(ShadowReadout.umbraLength(radius: 6371, sunDistance: Astro.au), 1.383e6, accuracy: 5e3)
        XCTAssertEqual(ShadowReadout.umbraLength(radius: 1737.4, sunDistance: Astro.au), 374_500, accuracy: 1500)
        XCTAssertEqual(ShadowReadout.umbraLength(radius: Catalog.body(.sol).radius, sunDistance: Astro.au), .infinity)
    }
    func testShadowStatesBehindTheEarth() {
        let sky = EphemerisSnapshot(time: start), e = sky[.earth].position, away = e.normalizedOrZero, side = away.anyPerpendicular, L = ShadowReadout.umbraLength(radius: Catalog.body(.earth).radius, sunDistance: e.length)
        func at(_ back: Double, _ out: Double) -> ShadowReadout { ShadowReadout(at: e + away * back + side * out, named: "Probe", in: sky) }
        XCTAssertEqual(at(300_000, 0).state, .umbra); XCTAssertEqual(at(300_000, 0).light, 0); XCTAssertEqual(at(300_000, 0).occluder, .earth)
        XCTAssertEqual(at(300_000, 6371).state, .penumbra); XCTAssertTrue((0.01...0.99).contains(at(300_000, 6371).light))
        XCTAssertEqual(at(L * 1.2, 0).state, .antumbra); XCTAssertLessThan(at(L * 1.2, 0).umbraWidth!, 0)
        XCTAssertEqual(at(300_000, 30_000).state, .sunlit); XCTAssertNil(at(300_000, 30_000).occluder)
        let deep = at(300_000, 0)
        XCTAssertEqual(deep.coneLength!, L, accuracy: 1); XCTAssertEqual(deep.umbraWidth!, 2 * 6371 * (1 - 300_000 / L), accuracy: 60); XCTAssertGreaterThan(deep.occluderRadius!, deep.sunRadius); XCTAssertLessThan(deep.separation!, 1)
        XCTAssertEqual(deep.sunRadius, 959.6, accuracy: 20)
    }
    func testEclipsePresetIsTotalOnTheGround() throws {
        let sky = EphemerisSnapshot(time: ExplorationPreset.eclipse.date), s = try XCTUnwrap(ShadowReadout(on: .earth, in: sky))
        XCTAssertEqual(s.occluder, .moon); XCTAssertTrue([.umbra, .antumbra].contains(s.state), s.state.title); XCTAssertLessThan(s.light, 0.12); XCTAssertGreaterThan(s.penumbraWidth!, 6000); XCTAssertLessThan(abs(s.umbraWidth!), 400)
        let io = try XCTUnwrap(ShadowReadout(on: .jupiter, in: EphemerisSnapshot(time: ExplorationPreset.galilean.date)))
        XCTAssertEqual(io.occluder, .io); XCTAssertEqual(io.state, .umbra)
    }
    func testRingShadow() throws {
        let t = ExplorationPreset.saturnRings.date, sky = EphemerisSnapshot(time: t)
        XCTAssertEqual(RingLight.sunHeight(at: t), 17, accuracy: 0.5)
        let s = try XCTUnwrap(ShadowReadout(on: .saturn, in: sky))
        XCTAssertEqual(s.state, .ringShadow); XCTAssertNotNil(s.ring); XCTAssertGreaterThan(s.ringDepth!, 1); XCTAssertLessThan(s.light, 0.4); XCTAssertLessThan(s.ringLatitude!, 0, "Northern Sun, southern shade")
        XCTAssertEqual(s.light, exp(-s.ringDepth!), accuracy: 1e-9)
        // Straight through the Cassini Division most light passes. The B ring stops nearly all of it.
        let c = sky[.saturn].position, pole = Catalog.body(.saturn).pole, sun = (-c).normalizedOrZero, flat = (sun - pole * sun.dot(pole)).normalizedOrZero
        func light(_ r: Double) -> Double { RingLight.shade(at: c + flat * r - (-(c + flat * r)).normalizedOrZero * 5000, in: sky)?.light ?? 1 }
        XCTAssertLessThan(light(106_000), 0.05); XCTAssertGreaterThan(light(118_800), 0.4); XCTAssertEqual(light(150_000), 1)
        XCTAssertNil(ShadowReadout(on: .sol, in: sky)); XCTAssertEqual(ShadowReadout(on: .venus, in: sky)?.state, .sunlit)
        XCTAssertEqual(ShadowReadout(ship: c + flat * 106_000 - sun * 9000, near: .saturn, in: sky).state, .ringShadow)
    }

    // MARK: Scale

    func testScaleBarUsesRoundNumbers() {
        for power in -4...9 { for k in [1.0, 1.7, 3.3, 8.9] {
            let per = k * pow(10, Double(power)), (length, width) = ScaleReadout.bar(perPoint: per, maximum: 210), unit = per * 210 >= 0.1 * Astro.au ? Astro.au : 1
            XCTAssertLessThanOrEqual(width, 210 * (1 + 1e-9)); XCTAssertGreaterThanOrEqual(width, 210 / 2.6); XCTAssertEqual(width * per / length, 1, accuracy: 1e-9)
            let digits = length / unit / pow(10, floor(log10(length / unit) + 1e-9)); XCTAssertTrue([1.0, 2, 5].contains { abs($0 - digits) < 1e-6 }, "\(length)")
        } }
        XCTAssertEqual(ScaleReadout.bar(perPoint: 0, maximum: 200).width, 0); XCTAssertEqual(ScaleReadout.bar(perPoint: .nan, maximum: 200).width, 0)
        XCTAssertEqual(ScaleReadout.label(0.02), "20 m"); XCTAssertEqual(ScaleReadout.label(20_000), "20,000 km"); XCTAssertEqual(ScaleReadout.label(2e6), "2 million km"); XCTAssertEqual(ScaleReadout.label(0.5 * Astro.au), "0.5 AU")
        let s = ScaleReadout(distance: 384_400, radius: 1737.4, fieldOfView: 46, height: 800)
        XCTAssertEqual(s.subjectWidth, 1865, accuracy: 5); XCTAssertEqual(ScaleReadout.span(distance: 100, fieldOfView: 90), 200, accuracy: 1e-9)
        // From the ground to the whole system the bar never leaves its space.
        for e in stride(from: -2.0, through: 10, by: 0.1) { let s = ScaleReadout(distance: pow(10, e), radius: 1, fieldOfView: 46, height: 700); XCTAssertTrue(s.width > 70 && s.width <= 210.001); XCTAssertFalse(s.label.contains("e"), s.label) }
    }

    // MARK: Presets

    func testEveryPresetIsReady() throws {
        XCTAssertEqual(ExplorationPreset.allCases.count, 17)
        for p in ExplorationPreset.allCases {
            let sky = EphemerisSnapshot(time: p.date)
            XCTAssertTrue((2549...2590).contains(p.date.calendar.year), p.title); XCTAssertFalse(p.note.isEmpty); XCTAssertEqual(p.overlays.isEmpty, p.isObservatory || p.isShowpiece, p.title)
            XCTAssertEqual(p.views.isEmpty, p.stage != .observer, p.title); XCTAssertEqual(p.landmark == nil, p.stage != .surface)
            for v in p.views {
                let view = v.shot.viewpoint(in: sky)
                XCTAssertTrue(view.position.length.isFinite && view.forward.length.isFinite); XCTAssertEqual(view.forward.length, 1, accuracy: 1e-9)
                for (i, b) in Catalog.bodies.enumerated() { XCTAssertGreaterThan((view.position - sky.states[i].position).length, b.radius * 1.2, "\(p.title) \(v.name)") }
            }
        }
    }
    func testPresetGeometry() throws {
        let mars = try XCTUnwrap(ExplorationPreset.marsPlan), sky = EphemerisSnapshot(time: mars.departure), e = sky[.earth].position, m = sky[.mars].position
        let lead = remainder(atan2(m.y, m.x) - atan2(e.y, e.x), 2 * .pi).degrees, h = HohmannTransfer(from: Catalog.body(.earth).semiMajorAxis, to: Catalog.body(.mars).semiMajorAxis, mu: Astro.sunMu)
        XCTAssertEqual(h.phaseAngle.degrees, 44.3, accuracy: 0.5); XCTAssertTrue((15...75).contains(lead), "\(lead)"); XCTAssertTrue((4.5...8).contains(mars.total), "\(mars.total)")
        XCTAssertEqual(LaplaceResonance.laps[0], 4.04, accuracy: 0.02); XCTAssertEqual(LaplaceResonance.laps[1], 2.015, accuracy: 0.01); XCTAssertEqual(LaplaceResonance.laps[2], 1); XCTAssertEqual(LaplaceResonance.drift, 0, accuracy: 0.05)
        XCTAssertTrue(LaplaceResonance.angles(in: sky).allSatisfy(\.isFinite))
    }
    func testShotsMixDragAndZoom() {
        let a = ViewShot(.earth, .sunward(phase: 10, tilt: 0), radii: 2), b = ViewShot(.earth, .sunward(phase: 50, tilt: 20), radii: 8), m = a.mixed(with: b, 0.5)
        XCTAssertEqual(m.distance, Catalog.body(.earth).radius * 4, accuracy: 1e-6); XCTAssertEqual(m.place, .sunward(phase: 30, tilt: 10)); XCTAssertEqual(a.mixed(with: b, 0), a); XCTAssertEqual(a.mixed(with: b, 1).distance, b.distance, accuracy: 1e-6)
        let sky = EphemerisSnapshot(time: start), v = a.viewpoint(in: sky), to = (sky[.earth].position - v.position).normalizedOrZero
        XCTAssertEqual(to.dot(v.forward), 1, accuracy: 1e-12); XCTAssertEqual(Observation.phaseAngle(at: sky[.earth].position, from: v.position).degrees, 10, accuracy: 0.02)
        var s = a
        s.drag(yaw: 1, pitch: 9); XCTAssertEqual(s.place, .sunward(phase: 10 + 1.0.degrees, tilt: 85))
        for _ in 0..<200 { s.zoom(0.8) }; XCTAssertEqual(s.distance, Catalog.body(.earth).radius * 1.22, accuracy: 1e-6)
        for _ in 0..<200 { s.zoom(1.5) }; XCTAssertEqual(s.distance, 60 * Astro.au, accuracy: 1)
    }
}
