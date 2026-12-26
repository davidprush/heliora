import simd
import XCTest
@testable import HelioraCore

final class TourTests: XCTestCase {
    private let tour = ShowcaseTour.standard

    func testTourHasNineStopsInTenToTwelveMinutes() {
        XCTAssertTrue((8...10).contains(tour.stops.count)); XCTAssertTrue((600...720).contains(tour.duration), "\(tour.duration)")
        XCTAssertEqual(tour.stops.reduce(0) { $0 + $1.seconds }, tour.duration, accuracy: 1e-9)
        XCTAssertEqual(Set(tour.stops.map(\.title)).count, tour.stops.count)
        for (i, l) in tour.legs.enumerated() {
            XCTAssertGreaterThanOrEqual(l.transit, 8); XCTAssertGreaterThanOrEqual(l.dwell, 18, "\(i)"); XCTAssertLessThan(l.caption.count, 130, l.caption)
            XCTAssertEqual(tour.stops[tour.stopOfLeg[i]].legs.contains { $0.caption == l.caption }, true)
        }
        let seen = Set(tour.legs.map(\.subject))
        for id in [BodyID.sol, .earth, .moon, .mars, .jupiter, .saturn, .enceladus, .titan, .uranus, .neptune, .pluto, .halley] { XCTAssertTrue(seen.contains(id), id.name) }
    }
    func testDatesStayInsideTheTablesAndCloseMovesShareAClock() {
        for (i, l) in tour.legs.enumerated() {
            XCTAssertTrue((2500...2700).contains(l.arrival.calendar.year), "\(i)")
            // Trips inside one planet's family never jump in time, so nothing near is seen to spin.
            guard i > 0, Catalog.family(of: l.from.anchor).first?.id == Catalog.family(of: tour.legs[i - 1].to.anchor).first?.id, l.from.anchor != .moon else { continue }
            let p = tour.legs[i - 1], gap = l.arrival - (p.arrival + p.rate * p.dwell)
            XCTAssertLessThan(abs(gap), max(p.rate, l.rate) * l.transit + 1, "\(i)")
        }
    }

    /// Walks the whole loop at 60 frames a second and measures every step.
    func testCameraNeverJumpsAndNeverEntersABody() {
        var d = TourDirector(tour: tour), before: (TourFrame, Vec3, BodyID)?
        var spin = 0.0, zoom = 0.0, nearest = Double.infinity, worst = ""
        for i in 0..<Int(tour.duration * 60 + 20 * 60) {
            let f = d.frame(), sky = EphemerisSnapshot(time: f.time), p = f.position(in: sky)
            XCTAssertTrue(p.length.isFinite && f.attitude.length.isFinite && f.fieldOfView > 5 && f.fieldOfView < 90)
            var close = Double.infinity, closest = BodyID.sol
            for (k, b) in Catalog.bodies.enumerated() { let r = (sky.states[k].position - p).length / b.radius; if r < close { close = r; closest = b.id } }
            if close < nearest { nearest = close; worst = "\(closest) at \(d.elapsed)" }
            if let (last, q, id) = before {
                spin = max(spin, 2 * acos(min(1, abs(simd_dot(last.attitude, f.attitude)))).degrees * 60)
                // Distance to the nearest body may only change by a few percent from one frame to the next.
                if id == closest { let was = (Ephemeris.state(of: id, at: last.time).position - q).length, now = (sky[id].position - p).length; zoom = max(zoom, abs(log(now / was))) }
                XCTAssertLessThan(abs(f.fieldOfView - last.fieldOfView), 0.5)
                XCTAssertLessThan((f.ship - last.ship).length, 0.004, "\(i)")
            }
            before = (f, p, closest)
            d.advance(by: 1.0 / 60)
        }
        XCTAssertLessThan(spin, 95, "degrees a second"); XCTAssertLessThan(zoom, 0.16); XCTAssertGreaterThan(nearest, 1.2, worst)
        print("tour: fastest turn \(spin) deg/s, zoom \(zoom), nearest \(nearest) radii, \(worst)")
    }
    func testTurnIsSmoothFromFrameToFrame() {
        var d = TourDirector(tour: tour), last: simd_quatd?, speed: Double?, jerk = 0.0, at = 0.0
        for _ in 0..<Int(tour.duration * 60) {
            let q = d.frame().attitude
            if let l = last { let w = 2 * acos(min(1, abs(simd_dot(l, q)))).degrees * 60; if let s = speed, abs(w - s) > jerk { jerk = abs(w - s); at = d.elapsed }; speed = w }
            last = q; d.advance(by: 1.0 / 60)
        }
        XCTAssertLessThan(jerk, 12, "at \(at)")
    }
    func testFlightEndsExactlyWhereTheStayBegins() {
        for i in tour.legs.indices {
            var d = TourDirector(tour: tour)
            d.cut(toLeg: i == 0 ? tour.legs.count - 1 : i - 1, share: 1)
            d.advance(by: 1e-6)
            XCTAssertEqual(d.leg, i); XCTAssertTrue(d.isTravelling)
            d.advance(by: d.current.transit - 1e-4)
            let a = d.frame()
            d.advance(by: 2e-4)
            let b = d.frame(), sky = EphemerisSnapshot(time: b.time)
            XCTAssertLessThan((a.position(in: EphemerisSnapshot(time: a.time)) - sky[a.anchor].position - (b.position(in: sky) - sky[a.anchor].position)).length / max(b.offset.length, 1), 0.01, "\(i)")
            XCTAssertGreaterThan(abs(simd_dot(a.attitude, b.attitude)), 0.99999); XCTAssertEqual(a.fieldOfView, b.fieldOfView, accuracy: 0.01)
        }
    }

    // MARK: Controls

    func testPauseHoldsThePicture() {
        var d = TourDirector(tour: tour); d.advance(by: 90); d.isPaused = true
        let f = d.frame(), e = d.elapsed
        d.advance(by: 30)
        XCTAssertEqual(d.elapsed, e); XCTAssertEqual(d.frame().time, f.time); XCTAssertEqual(d.frame().offset, f.offset)
        d.isPaused = false; d.advance(by: 1)
        XCTAssertEqual(d.elapsed, e + 1, accuracy: 1e-9)
    }
    func testNextAndPreviousGlideFromThePresentView() {
        var d = TourDirector(tour: tour)
        for wanted in Array(1..<tour.stops.count) + [0] {
            d.advance(by: 21)
            let sky = EphemerisSnapshot(time: d.frame().time), before = d.frame()
            d.next()
            let after = d.frame()
            XCTAssertEqual(d.stop, wanted); XCTAssertTrue(d.isTravelling)
            XCTAssertLessThan((after.position(in: sky) - before.position(in: sky)).length, 1e-3 * max(1, before.offset.length)); XCTAssertGreaterThan(abs(simd_dot(after.attitude, before.attitude)), 0.999999)
        }
        d.previous(); XCTAssertEqual(d.stop, tour.stops.count - 1)
        d.previous(); XCTAssertEqual(d.stop, tour.stops.count - 2)
        d.go(to: 99); XCTAssertEqual(d.stop, tour.stops.count - 2)
        // Pressed in the middle of a flight.
        d.advance(by: 6); d.next(); d.advance(by: 5); d.next(); d.advance(by: 7); d.previous()
        for _ in 0..<1200 { d.advance(by: 1.0 / 60); let f = d.frame(); XCTAssertTrue(f.offset.length.isFinite && f.attitude.length.isFinite) }
    }
    func testLoopWrapsAndASinglePassEnds() {
        var d = TourDirector(tour: tour)
        d.advance(by: tour.duration)
        XCTAssertEqual(d.stop, 0); XCTAssertFalse(d.isFinished); XCTAssertEqual(d.elapsed, tour.legs[0].transit, accuracy: 1e-6)
        var once = TourDirector(tour: tour); once.loops = false
        once.advance(by: tour.duration * 3)
        XCTAssertTrue(once.isFinished); XCTAssertEqual(once.stop, tour.stops.count - 1); XCTAssertEqual(once.remaining, 0, accuracy: 1e-9); XCTAssertEqual(once.progress, 1)
        once.advance(by: 5); XCTAssertTrue(once.isFinished)
        once.go(to: 2); XCTAssertFalse(once.isFinished); XCTAssertEqual(once.stop, 2)
    }
    func testTourRepeatsExactly() {
        func run() -> [TourFrame] { var d = TourDirector(tour: tour); return (0..<60).map { _ in d.advance(by: 11.3); return d.frame() } }
        for (a, b) in zip(run(), run()) { XCTAssertEqual(a.time, b.time); XCTAssertEqual(a.offset, b.offset); XCTAssertEqual(a.attitude, b.attitude) }
    }
    func testStartsFromTheCrewsOwnCamera() {
        let sky = EphemerisSnapshot(time: .campaignStart), start = TourFrame(time: .campaignStart, anchor: .earth, offset: [7000, 100, 300], attitude: .looking(along: [0, 1, 0.2], up: [0, 0, 1]), fieldOfView: 46, ship: [0.12, 0, 0])
        let d = TourDirector(tour: tour, from: start), f = d.frame()
        XCTAssertEqual(f.time, .campaignStart); XCTAssertLessThan((f.position(in: sky) - start.position(in: sky)).length, 1e-3); XCTAssertGreaterThan(abs(simd_dot(f.attitude, start.attitude)), 0.9999999); XCTAssertEqual(f.ship, start.ship)
    }
    func testEasing() {
        for f in [Ease.cubic(_:), Ease.quintic(_:)] {
            XCTAssertEqual(f(0), 0); XCTAssertEqual(f(1), 1); XCTAssertEqual(f(0.5), 0.5, accuracy: 1e-12); XCTAssertEqual(f(-3), 0); XCTAssertEqual(f(4), 1)
            XCTAssertEqual((f(1e-4) - f(0)) / 1e-4, 0, accuracy: 1e-3); XCTAssertEqual((f(1) - f(1 - 1e-4)) / 1e-4, 0, accuracy: 1e-3)
        }
        XCTAssertEqual(Ease.mixScale(10, 1000, 0.5), 100, accuracy: 1e-9)
    }
}
