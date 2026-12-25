import simd
import XCTest
@testable import HelioraCore

final class StagingTests: XCTestCase {
    private final class Probe: SimulationExtension {
        let identifier = "probe"
        var events: [SimulationEvent] = [], seconds = 0.0, commands: [ExtensionCommand] = []
        func handle(_ event: SimulationEvent) { events.append(event) }
        func step(seconds: Double, simulation: Simulation) -> [ExtensionCommand] { self.seconds += seconds; defer { commands = [] }; return commands }
    }
    func testExtensionsSeeEventsAndSendCommands() {
        let sim = Simulation(), p = Probe()
        sim.extensions.register(p); sim.extensions.register(p)
        XCTAssertEqual(sim.extensions.extensions.count, 1)
        let v = sim.ship.local.velocity
        p.commands = [.setTarget(.mars), .applyImpulse([0.5, 0, 0])]
        sim.step(realSeconds: 1 / 60)
        XCTAssertEqual(sim.target, .mars); XCTAssertTrue(p.events.contains(.targetChanged(.mars))); XCTAssertEqual(p.seconds, 1 / 60, accuracy: 1e-9)
        XCTAssertEqual((sim.ship.local.velocity - v).x, 0.5, accuracy: 0.001)
        sim.extensions.remove("probe")
        XCTAssertTrue(sim.extensions.extensions.isEmpty)
    }
    func testDysonStagesAndBeacons() {
        XCTAssertEqual(DysonStage.allCases.count, 5); XCTAssertEqual(DysonStage.survey.next, .materialLift); XCTAssertNil(DysonStage.defendedShell.next)
        let b = SurveyBeacons(), t = b.telemetry(at: .campaignStart)
        XCTAssertEqual(b.orbits.count, 240); XCTAssertEqual(t.collectors, 240); XCTAssertEqual(t.stage, .survey); XCTAssertGreaterThan(t.power, 0)
    }
    func testLedgerNeverGoesNegative() {
        var l = ResourceLedger([.regolith: 10])
        let n = FoundryNode(id: "smelter", role: .smelter, site: .mercury, consumes: [.regolith: 4], produces: [.metal: 1])
        XCTAssertEqual(l.run(n, days: 10), 0.25, accuracy: 1e-9)
        XCTAssertEqual(l.stock[.regolith]!, 0, accuracy: 1e-9); XCTAssertEqual(l.stock[.metal]!, 2.5, accuracy: 1e-9)
    }
    func testTracksGrowLessCertainAndSolutionsLeadTheTarget() throws {
        let t0 = SimulationTime.campaignStart, track = SensorTrack(id: UUID(), state: StateVector(position: [0, 200, 0], velocity: [5, 0, 0]), observed: t0, uncertainty: 0.02, classification: .hostile)
        XCTAssertGreaterThan(track.predicted(at: t0 + 60).uncertainty, track.uncertainty)
        let gun = try XCTUnwrap(WeaponMount.stagedMounts.first { $0.kind == .railgun }), shot = try XCTUnwrap(BallisticResolver().solution(mount: gun, shooter: StateVector(), track: track))
        XCTAssertGreaterThan(shot.aim.x, 0); XCTAssertGreaterThan(shot.flightTime, 0); XCTAssertTrue((0...1).contains(shot.hitProbability))
    }
    func testAdvisorExplainsItself() {
        let base = TacticalSituation(time: .campaignStart, ship: StateVector(), deltaV: 1000, radiatorLoad: 0.2, tracks: [])
        XCTAssertEqual(BaselineAdvisor().recommend(base).first?.action, .hold)
        var hot = base
        hot.radiatorLoad = 0.97
        let r = BaselineAdvisor().recommend(hot)
        XCTAssertEqual(r.first?.action, .coolDown); XCTAssertFalse(r[0].reason.isEmpty)
    }
    func testMissionAndProgress() throws {
        let sim = Simulation(), m = MissionContract(id: "a", title: "Moon run", briefing: "", objectives: [.orbit(.moon, maxEccentricity: 0.1)], reward: 5)
        XCTAssertFalse(m.completed(by: sim, deltaVAtStart: sim.deltaVRemaining))
        sim.place(at: .moon, altitude: 100)
        XCTAssertTrue(m.completed(by: sim, deltaVAtStart: sim.deltaVRemaining))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"), store = FileProgressionStore(url: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try store.load(), Progress())
        var p = Progress()
        p.completed = ["a"]; p.credits = 5; p.dysonStage = .materialLift
        try store.save(p)
        XCTAssertEqual(try store.load(), p)
    }
    func testCrewStationsAreEnforced() throws {
        let s = LocalCoopSession(), pilot = UUID(), gunner = UUID(), t = SimulationTime.campaignStart
        s.join(pilot, as: [.pilot]); s.join(gunner, as: [.tactical, .engineering])
        func send(_ who: UUID, _ n: Int, _ c: CrewControl) throws { try s.submit(CrewCommand(sender: who, sequence: n, time: t, control: c, values: [1])) }
        try send(pilot, 0, .throttle); try send(gunner, 0, .weapons)
        XCTAssertThrowsError(try send(pilot, 1, .weapons)) { XCTAssertEqual($0 as? CoopError, .wrongStation(.weapons)) }
        XCTAssertThrowsError(try send(pilot, 0, .throttle)) { XCTAssertEqual($0 as? CoopError, .stale) }
        XCTAssertThrowsError(try send(UUID(), 0, .throttle)) { XCTAssertEqual($0 as? CoopError, .notInCrew) }
        XCTAssertEqual(s.drain().count, 2); XCTAssertTrue(s.drain().isEmpty)
        XCTAssertEqual(Set(CrewRole.allCases.flatMap(\.controls)), Set(CrewControl.allCases))
    }
}
