import XCTest
import simd
@testable import HelioraCore

/// The bodies, points, shadows and readings added in Sim Phase 1.
final class SkyTests: XCTestCase {
    private let start = SimulationTime.campaignStart
    private lazy var sky = EphemerisSnapshot(time: start)

    // MARK: Small bodies

    func testSmallBodiesFollowTheirOrbits() {
        for id in [BodyID.ceres, .vesta] + BodyID.comets {
            let b = Catalog.body(id), a = b.semiMajorAxis, e = b.eccentricity
            var low = Double.infinity, high = 0.0
            for k in 0...400 { let r = Ephemeris.state(of: id, at: start + b.periodDays * Astro.day * Double(k) / 400).position.length; low = min(low, r); high = max(high, r) }
            XCTAssertGreaterThanOrEqual(low, a * (1 - e) * 0.9999, b.name); XCTAssertLessThan(high, a * (1 + e) * 1.0001, b.name)
            XCTAssertLessThan(high / low, (1 + e) / (1 - e) * 1.001)
            // The orbit matches the Sun's gravity: speed from the ephemeris agrees with vis-viva.
            let s = sky[id]
            XCTAssertEqual(s.velocity.length, sqrt(Astro.sunMu * (2 / s.position.length - 1 / a)), accuracy: 1e-3, b.name)
        }
        XCTAssertEqual(Catalog.body(.halley).periodDays / 365.25, 75.3, accuracy: 0.3)
        XCTAssertEqual(Catalog.body(.encke).periodDays / 365.25, 3.30, accuracy: 0.02)
        XCTAssertEqual(Catalog.body(.ceres).periodDays / 365.25, 4.60, accuracy: 0.02)
    }
    func testKnownPerihelia() {
        XCTAssertEqual(Ephemeris.state(of: .churyumov, at: SimulationTime(year: 2015, month: 8, day: 13, hour: 2)).position.length / Astro.au, 1.243, accuracy: 0.002)
        XCTAssertEqual(Ephemeris.state(of: .encke, at: SimulationTime(year: 2023, month: 10, day: 22, hour: 12)).position.length / Astro.au, 0.336, accuracy: 0.002)
        XCTAssertGreaterThan(sky[.halley].position.length / Astro.au, 30)
        XCTAssertGreaterThan(Catalog.body(.halley).inclinationDegrees, 90, "Halley goes the other way round")
    }
    func testBodyListsStayInOrder() {
        XCTAssertEqual(BodyID.moons.count, 21)
        XCTAssertEqual(BodyID.allCases.prefix(31).last, .charon, "crew commands count on the 1.0.0 order")
        XCTAssertEqual(Catalog.bodies.map(\.id), BodyID.allCases)
        XCTAssertEqual(Catalog.body(.ceres).kind, .dwarfPlanet); XCTAssertEqual(Catalog.body(.vesta).kind, .asteroid)
        XCTAssertEqual(Catalog.body(.halley).kind, .comet); XCTAssertEqual(Catalog.body(.titan).classTitle, "Moon of Saturn")
        XCTAssertEqual(Set(Catalog.family(of: .io).map(\.id)), [.jupiter, .io, .europa, .ganymede, .callisto])
    }
    func testOrbitPathOfAComet() {
        let path = Ephemeris.orbitPath(of: Catalog.body(.halley), at: start, segments: 200)
        XCTAssertLessThan(path.map { ($0 - sky[.halley].position).length }.min()!, 1e6)
        XCTAssertEqual(path.map(\.length).min()! / Astro.au, 0.586, accuracy: 0.01)
        XCTAssertEqual(path.map(\.length).max()! / Astro.au, 35.08, accuracy: 0.1)
    }

    // MARK: Comet tails

    private func passage(_ id: BodyID) -> SimulationTime { SkyEvents.perihelion(of: id, after: start)!.time }
    func testIonTailPointsAwayFromTheSun() {
        for id in BodyID.comets { for days in [-60.0, -20, 0, 20, 60] {
            let s = Ephemeris.state(of: id, at: passage(id) + days * Astro.day), t = CometTails(id, state: s)
            let angle = acos((t.ion.normalizedOrZero.dot(s.position.normalizedOrZero)).clamped(-1, 1)).degrees
            XCTAssertLessThan(angle, 10, "\(id) \(days)")
        } }
    }
    func testDustTailTrailsAndCurves() {
        let s = Ephemeris.state(of: .halley, at: passage(.halley) + 20 * Astro.day), t = CometTails(.halley, state: s)
        let out = s.position.normalizedOrZero, tip = t.dustPosition(1)
        XCTAssertGreaterThan(tip.dot(out), 0, "light pressure pushes dust outwards")
        XCTAssertLessThan(tip.dot(s.velocity - s.velocity.dot(out) * out), 0, "dust falls behind")
        XCTAssertGreaterThan(t.dustPosition(0.5).cross(tip).length / (tip.length * t.dustPosition(0.5).length), 0.02, "and the tail is curved")
        let ion = t.ion.normalizedOrZero, dust = tip.normalizedOrZero
        XCTAssertGreaterThan(acos(ion.dot(dust)).degrees, 5)
        XCTAssertTrue((1e6...3e8).contains(tip.length), "\(tip.length)")
    }
    func testActivityRisesTowardsPerihelion() {
        XCTAssertEqual(CometTails.sublimation(atAU: 1), 1, accuracy: 0.02)
        var last = Double.infinity
        for r in stride(from: 0.3, through: 6, by: 0.1) { let g = CometTails.sublimation(atAU: r); XCTAssertLessThan(g, last); last = g }
        XCTAssertLessThan(CometTails.sublimation(atAU: 5), 1e-3)
        let near = CometTails(.halley, state: Ephemeris.state(of: .halley, at: passage(.halley)))
        XCTAssertTrue(near.isActive); XCTAssertFalse(CometTails(.halley, in: sky).isActive, "quiet near aphelion in 2549")
    }

    // MARK: Lagrange points

    func testSunEarthPoints() {
        let e = sky[.earth].position, d = e.length
        func at(_ id: LagrangeID) -> Vec3 { LagrangePoints.state(of: id, in: sky).position }
        XCTAssertEqual((at(.earthSunL1) - e).length / d, 0.009_97, accuracy: 0.0001)
        XCTAssertEqual((at(.earthSunL2) - e).length / d, 0.010_04, accuracy: 0.0001)
        XCTAssertLessThan(at(.earthSunL1).length, d); XCTAssertGreaterThan(at(.earthSunL2).length, d)
        XCTAssertEqual(at(.earthSunL3).normalizedOrZero.dot(e / d), -1, accuracy: 1e-9)
        for id in [LagrangeID.earthSunL4, .earthSunL5] { XCTAssertEqual(at(id).length, d, accuracy: 1); XCTAssertEqual((at(id) - e).length, d, accuracy: 1) }
        XCTAssertGreaterThan(sky[.earth].velocity.dot(at(.earthSunL4)), 0, "L4 leads"); XCTAssertLessThan(sky[.earth].velocity.dot(at(.earthSunL5)), 0)
    }
    func testEarthMoonPoints() {
        let e = sky[.earth], m = sky[.moon], d = (m.position - e.position).length
        for id in [LagrangeID.earthMoonL4, .earthMoonL5] {
            let s = LagrangePoints.state(of: id, in: sky)
            XCTAssertEqual((s.position - e.position).length, d, accuracy: 0.01); XCTAssertEqual((s.position - m.position).length, d, accuracy: 0.01)
            XCTAssertEqual((s.velocity - e.velocity).length, (m.velocity - e.velocity).length, accuracy: 1e-6)
        }
    }
    func testCollinearPointsBalance() {
        // Beside L1 and L2 the pull and the turning frame cancel, for light and heavy partners alike.
        for m in [3.04e-6, 0.0121, 0.3] { for n in 1...3 {
            let x = LagrangePoints.place(number: n, massShare: m).along - m, a = x + m, b = x - 1 + m
            XCTAssertEqual(x - (1 - m) * a / pow(abs(a), 3) - m * b / pow(abs(b), 3), 0, accuracy: 1e-6, "L\(n) \(m)")
        } }
        XCTAssertEqual(LagrangePoints.place(number: 1, massShare: 0.012_15).along, 0.849_1, accuracy: 0.001)
    }
    func testShipStaysNearAStablePoint() {
        let sim = Simulation()
        XCTAssertEqual(sim.issue(.placeAtPoint(.earthMoonL4)), .applied)
        XCTAssertEqual(sim.ship.reference, .earth)
        XCTAssertLessThan((sim.shipState.position - LagrangePoints.state(of: .earthMoonL4, in: sim.ephemeris).position).length, 0.01)
        XCTAssertEqual(sim.issue(.placeAtPoint(.earthSunL1)), .applied); XCTAssertEqual(sim.ship.reference, .sol)
        sim.requestedWarp = 1000
        for _ in 0..<600 { sim.advance(by: 1.0 / 60) }
        XCTAssertLessThan((sim.shipState.position - LagrangePoints.state(of: .earthSunL1, in: sim.ephemeris).position).length, 5_000)
    }

    // MARK: Distance, light and phase

    func testPhaseAngle() {
        let p = Vec3(1e8, 0, 0)
        XCTAssertEqual(Observation.phaseAngle(at: p, from: Vec3(5e7, 0, 0)), 0, accuracy: 1e-12)
        XCTAssertEqual(Observation.phaseAngle(at: p, from: Vec3(2e8, 0, 0)), .pi, accuracy: 1e-12)
        XCTAssertEqual(Observation.phaseAngle(at: p, from: Vec3(1e8, 4e6, 0)), .pi / 2, accuracy: 1e-12)
        XCTAssertNil(Observation(of: .sol, from: p, in: sky).phase)
        XCTAssertEqual(Observation(of: p, from: Vec3(1e8, 4e6, 0)).litShare!, 0.5, accuracy: 1e-12)
    }
    func testABodyInFrontHidesTheTarget() {
        let sky = EphemerisSnapshot(time: .campaignStart), earth = sky[.earth].position, moon = sky[.moon].position, out = (moon - earth).normalizedOrZero
        XCTAssertEqual(Observation.blocker(of: moon, from: earth - out * 7000, in: sky, except: .moon), .earth)
        XCTAssertNil(Observation.blocker(of: moon, from: earth + out * 7000, in: sky, except: .moon))
        XCTAssertEqual(Observation.blocker(of: earth, from: moon + out * 2000, in: sky, except: .earth), .moon)
    }
    func testLightTimeAndAngularSize() {
        let sun = Observation(of: .sol, from: Vec3(Astro.au, 0, 0), in: sky)
        XCTAssertEqual(sun.lightTime, 499.005, accuracy: 0.001)
        XCTAssertEqual(Readout.lightTime(sun.lightTime), "8m 19.0s")
        XCTAssertEqual(sun.angularDiameter, 1919, accuracy: 2)
        XCTAssertEqual(Observation.angularDiameter(radius: 1737.4, range: 384_400), 1864.5, accuracy: 1)
        XCTAssertEqual(Readout.lightTime(1.28), "1.3s"); XCTAssertEqual(Readout.lightTime(3725.04), "1h 02m 05.0s"); XCTAssertEqual(Readout.lightTime(59.96), "1m 00.0s"); XCTAssertEqual(Readout.lightTime(0.0014), "1.4 ms")
        XCTAssertEqual(Readout.arc(0.1384), "0.14″"); XCTAssertEqual(Readout.arc(1919), "1,919″")
    }
    func testTelescope() {
        XCTAssertEqual(Telescope.resolution, 0.1384, accuracy: 0.0002)
        XCTAssertFalse(Telescope.resolves(0.1)); XCTAssertTrue(Telescope.resolves(0.2))
        XCTAssertEqual(Telescope(magnification: 1).field.degrees, 46, accuracy: 1e-9)
        for arc in [20.0, 200, 40_000] { let t = Telescope.fitting(arcseconds: arc); XCTAssertEqual(t.fieldArcseconds * 0.62, arc, accuracy: arc * 1e-6) }
        XCTAssertEqual(Telescope.fitting(arcseconds: 0).magnification, Telescope.maximumMagnification)
        XCTAssertEqual(Telescope(magnification: 0.1).magnification, 1)
    }

    // MARK: Shadows

    func testShadowRegions() {
        // The Earth's shadow at the Moon's distance: about 4,600 km of umbra and 8,200 km of penumbra.
        let e = Vec3(Astro.au, 0, 0), behind = Astro.au + 384_400, r = Catalog.body(.earth).radius
        func look(_ y: Double) -> SunlightView { SunlightView(from: Vec3(behind, y, 0), body: e, radius: r) }
        XCTAssertEqual(look(0).region, .umbra); XCTAssertEqual(look(0).share, 0)
        XCTAssertEqual(look(4_500).region, .umbra); XCTAssertEqual(look(6_400).region, .penumbra); XCTAssertEqual(look(9_000).region, .sunlit)
        XCTAssertEqual(look(9_000).share, 1)
        var last = -1.0
        for y in stride(from: 4_600.0, through: 8_200, by: 200) { let s = look(y).share; XCTAssertGreaterThanOrEqual(s, last); last = s }
        XCTAssertEqual(look(6_400).share, 0.5, accuracy: 0.06)
        // Nothing between the point and the Sun.
        XCTAssertEqual(SunlightView(from: Vec3(Astro.au - 1e6, 0, 0), body: e, radius: r).region, .sunlit)
        // A moon too small to cover the Sun leaves a ring.
        let ring = SunlightView(from: Vec3(Astro.au + 420_000, 0, 0), body: e, radius: 1737.4)
        XCTAssertEqual(ring.region, .antumbra); XCTAssertTrue((0.05...0.4).contains(ring.share))
        XCTAssertEqual(SunlightView.overlap(sun: 1, disc: 1, gap: 0.8079), 0.5, accuracy: 0.001)
    }
    func testPredictedLunarEclipse() throws {
        let event = try XCTUnwrap(SkyEvents.eclipse(on: .moon, by: .earth, after: start)), at = EphemerisSnapshot(time: event.time)
        XCTAssertGreaterThan(event.time, start)
        XCTAssertEqual(Eclipse.occluders(on: .moon, in: at).map(\.id), [.earth])
        XCTAssertLessThan(Eclipse.occluders(on: .moon, in: EphemerisSnapshot(time: event.time + 10 * Astro.day)).count, 1)
        // The best aligned point of the Moon really is darker at that time, and clear a day later.
        func darkest(_ s: EphemerisSnapshot) -> Double {
            let m = s[.moon].position, x = m.normalizedOrZero.anyPerpendicular, y = m.normalizedOrZero.cross(x)
            return (0..<36).map { k in let a = Double(k) / 36 * 2 * .pi; return Eclipse.sunlight(at: m + (x * cos(a) + y * sin(a)) * 1_760, in: s).view.share }.min()!
        }
        XCTAssertLessThan(darkest(at), 0.99); XCTAssertEqual(darkest(EphemerisSnapshot(time: event.time + Astro.day)), 1)
    }
    func testPredictedSolarEclipseAndGalileanShadow() throws {
        let solar = try XCTUnwrap(SkyEvents.eclipse(on: .earth, by: .moon, after: start)), at = EphemerisSnapshot(time: solar.time)
        XCTAssertEqual(Eclipse.occluders(on: .earth, in: at).first?.id, .moon)
        let io = try XCTUnwrap(SkyEvents.eclipse(on: .jupiter, by: .io, after: start))
        XCTAssertLessThan(io.time - start, 3 * Astro.day)
        let spot = EphemerisSnapshot(time: io.time), j = spot[.jupiter].position, a = Eclipse.alignment(of: .io, on: .jupiter, occluderAt: spot[.io].position, bodyAt: j)
        XCTAssertTrue(a.isEclipse); XCTAssertEqual(a.region, .umbra)
        XCTAssertGreaterThan(a.penumbra, a.umbra)
    }
    func testShipInShadow() {
        let sun = -sky[.earth].position.normalizedOrZero, e = sky[.earth].position
        let night = Eclipse.sunlight(at: e - sun * 7_000, in: sky), day = Eclipse.sunlight(at: e + sun * 7_000, in: sky)
        XCTAssertEqual(night.view.region, .umbra); XCTAssertEqual(night.by, .earth); XCTAssertEqual(day.view.share, 1); XCTAssertNil(day.by)
    }

    // MARK: Events

    func testEventsAreInOrderAndAhead() {
        let events = SkyEvents.upcoming(after: start)
        XCTAssertGreaterThanOrEqual(events.count, 11)
        XCTAssertEqual(events.map(\.time), events.map(\.time).sorted()); XCTAssertTrue(events.allSatisfy { $0.time > start })
        XCTAssertEqual(Set(events.map(\.id)).count, events.count)
        let mars = events.first { $0.body == .mars }!, sky = EphemerisSnapshot(time: mars.time)
        XCTAssertLessThan(sky[.earth].position.normalizedOrZero.cross(sky[.mars].position.normalizedOrZero).length, 0.08)
        XCTAssertGreaterThan(sky[.earth].position.dot(sky[.mars].position), 0)
        for e in events where e.kind == .transit {
            let s = EphemerisSnapshot(time: e.time), o = Observation(of: .sol, from: s[.earth].position, in: s), p = s[e.other!].position - s[.earth].position
            XCTAssertLessThan(acos((p.normalizedOrZero.dot(-s[.earth].position.normalizedOrZero)).clamped(-1, 1)) / Observation.arcsecond, o.angularDiameter / 2)
        }
        XCTAssertEqual(events.first { $0.body == .halley }!.time.calendar.year, 2586, accuracy: 2)
    }
    func testJumpMovesTheClockAndKeepsTheOrbit() {
        let sim = Simulation(), before = sim.ship.local, date = start + 40 * Astro.day
        XCTAssertEqual(sim.issue(.jump(date)), .applied)
        XCTAssertEqual(sim.time, date); XCTAssertEqual(sim.ship.local, before); XCTAssertEqual(sim.ephemeris.time, date)
        guard case .refused = sim.issue(.jump(SimulationTime(seconds: .nan))) else { return XCTFail("a broken date must be refused") }
        sim.issue(.transfer(.mars))
        guard case .refused = sim.issue(.jump(start)) else { return XCTFail("no jump during a transfer") }
    }
}
