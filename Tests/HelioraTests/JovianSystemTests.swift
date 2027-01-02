import HelioraCore
@testable import HelioraMetal
import simd
import XCTest

final class JovianSystemTests: XCTestCase {
    func testJupiterRotationAndGalileanLaplaceResonance() {
        // Jupiter sidereal rotation period ~9.925 hours.
        XCTAssertEqual(JovianSystem.jupiterRotationPeriodHours, 9.925, accuracy: 0.01)

        let res = JovianSystem.laplaceResonance(at: SimulationTime.campaignStart)
        XCTAssertEqual(res.ioPeriodDays, 1.769138, accuracy: 1e-4)
        XCTAssertEqual(res.europaPeriodDays, 3.551181, accuracy: 1e-4)
        XCTAssertEqual(res.ganymedePeriodDays, 7.154553, accuracy: 1e-4)
        XCTAssertEqual(res.callistoPeriodDays, 16.689017, accuracy: 1e-4)

        // 1:2:4 Laplace resonance ratios & exact mean-motion relation n_Io - 3*n_Eu + 2*n_Ga ≈ 0.
        XCTAssertEqual(res.europaToIoRatio, 2.007, accuracy: 0.01)
        XCTAssertEqual(res.ganymedeToEuropaRatio, 2.015, accuracy: 0.01)
        XCTAssertEqual(res.ganymedeToIoRatio, 4.044, accuracy: 0.01)
        XCTAssertLessThan(abs(res.meanMotionRelationDegPerDay), 0.01)
        XCTAssertGreaterThanOrEqual(res.laplaceAngleDeg, 0.0)
        XCTAssertLessThan(res.laplaceAngleDeg, 360.0)
    }

    func testIoPlasmaTorusMagneticTiltAndExtent() {
        XCTAssertEqual(JovianSystem.ioTorusTiltDegrees, 9.6, accuracy: 0.01)
        XCTAssertLessThan(JovianSystem.ioTorusInnerRadii, JovianSystem.ioTorusPeakRadii)
        XCTAssertLessThan(JovianSystem.ioTorusPeakRadii, JovianSystem.ioTorusOuterRadii)

        let q = Catalog.body(.jupiter).orientation(at: SimulationTime.campaignStart)
        let spinPole = q.act(Vec3(0, 0, 1)).normalizedOrZero
        let torusAxis = JovianSystem.ioTorusAxis(orientation: q)
        let tiltDeg = acos(spinPole.dot(torusAxis).clamped(-1, 1)).degrees
        XCTAssertEqual(tiltDeg, 9.6, accuracy: 0.05)
    }

    func testUpcomingJovianEventsOrderingAndGeometry() {
        let start = SimulationTime.campaignStart
        let events = JovianSystem.upcomingEvents(after: start, limit: 16, spanDays: 14.0)
        XCTAssertGreaterThanOrEqual(events.count, 6)

        // Strictly chronological and strictly after start.
        for i in events.indices {
            XCTAssertGreaterThan(events[i].time.seconds, start.seconds)
            XCTAssertGreaterThan(events[i].durationMinutes, 10.0)
            if i > 0 {
                XCTAssertGreaterThanOrEqual(events[i].time.seconds, events[i - 1].time.seconds)
            }
        }

        // Must include both shadow transits and eclipses from real geometry.
        XCTAssertTrue(events.contains { $0.kind == .shadowTransit })
        XCTAssertTrue(events.contains { $0.kind == .eclipse })

        // Verify a shadow transit event actually yields an active occluder on Jupiter in EphemerisSnapshot.
        if let shd = events.first(where: { $0.kind == .shadowTransit }) {
            let sky = EphemerisSnapshot(time: shd.time)
            let occluders = Eclipse.occluders(on: .jupiter, in: sky)
            XCTAssertTrue(occluders.contains { $0.id == shd.moon }, "Expected \(shd.moon) to occlude sunlight on Jupiter at shadow transit")
        }
    }

    func testDemoDirectorIncludesJovianSystemAndPerformanceBudget() throws {
        XCTAssertTrue(DemoDirectorPreset.allCases.contains(.jovianSystem))
        XCTAssertEqual(PerformanceBudget.targetFPS, 60.0)
        XCTAssertEqual(PerformanceBudget.maxFrameP95Ms, 16.7, accuracy: 0.01)
        XCTAssertEqual(PerformanceBudget.maxAppRAMBytes, 3 * 1024 * 1024 * 1024)
        XCTAssertEqual(PerformanceBudget.maxTerrainCacheBytes, 768 * 1024 * 1024)

        let ram = PerformanceBudget.processFootprintBytes()
        XCTAssertGreaterThan(ram, 0)
        XCTAssertLessThan(ram, PerformanceBudget.maxAppRAMBytes)

        // Verify SelfCheckJSONReport produces pure JSON with version 1.14.0 build 21 and staging200Parked true.
        let json = try SelfCheckJSONReport.encodeJSON(tabs: ["Flight Deck", "Solar Orrery"], elapsedSeconds: 9.5)
        let data = try XCTUnwrap(json.data(using: .utf8))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["version"] as? String, "1.16.0")
        XCTAssertEqual(obj["build"] as? Int, 31)
        let subs = try XCTUnwrap(obj["subsystems"] as? [String: Any])
        XCTAssertEqual(subs["staging200Parked"] as? Bool, true)
        XCTAssertEqual(subs["jovianSystemRealism"] as? Bool, true)
    }

    func testJovianShowcaseSceneBuildsCleanly() {
        let builder = SceneBuilder()
        var opts = RenderOptions()
        opts.samples = 4
        for mode in JovianViewMode.allCases {
            let scene = builder.jovianShowcase(mode: mode, at: SimulationTime.campaignStart, size: [2560, 1600], options: opts, clock: 40)
            XCTAssertFalse(scene.spheres.isEmpty)
            if mode != .galileanMoons {
                XCTAssertFalse(scene.auroras.isEmpty)
                XCTAssertFalse(scene.dustRings.isEmpty)
            } else {
                XCTAssertEqual(scene.spheres.count, 4)
            }
        }
    }
}
