import simd
import XCTest
@testable import HelioraCore

final class CommandTests: XCTestCase {
    /// A flight that uses every kind of command, on the frame lengths of an uneven display.
    private func busyFlight(record: Bool) -> (Simulation, FlightRecording?) {
        let sim = Simulation()
        sim.issue(.newFlight(.fullSystems))
        if record { sim.startRecording() }
        var random = SeededRandom(seed: 11)
        for i in 0..<2400 {
            switch i {
            case 30: sim.submit(.hold(.prograde), from: .keyboard)
            case 60: sim.submit(.throttle(1), from: .controller)
            case 90: sim.submit(.radiators(0))
            case 200: sim.submit(.radar(true)); sim.submit(.lidar(true))
            case 400: sim.submit(.track(sim.systems.tracks.first { $0.kind == .targetDrone }?.id))
            case 420: sim.submit(.throttle(0)); sim.submit(.hold(.contact)); sim.submit(.radiators(1))
            case 700...1500 where i % 125 == 0: sim.submit(.fire(mount: i % 250 == 0 ? "spinal" : "dorsal"))
            case 1550: sim.submit(.damageDrill); sim.submit(.damageDrill)
            case 1560: if let c = sim.systems.damage.worst { sim.submit(.isolate(c, true)); sim.submit(.repair(c)) }
            case 1600: sim.submit(.warp(50))
            case 2100: sim.submit(.warp(1)); sim.submit(.transfer(.moon))
            default: if i % 40 == 5 { sim.submit(.steer(FlightInput(rotation: Vec3(random.range(-1, 1), random.range(-1, 1), 0))), from: .controller) } else if i % 40 == 12 { sim.submit(.steer(FlightInput()), from: .controller) }
            }
            sim.step(realSeconds: random.range(0.012, 0.022))
        }
        return (sim, record ? sim.stopRecording() : nil)
    }

    func testTwoRunsAgreeToTheLastBit() {
        let a = busyFlight(record: false).0, b = busyFlight(record: false).0
        XCTAssertEqual(a.snapshot, b.snapshot); XCTAssertEqual(a.snapshot.digest, b.snapshot.digest)
        XCTAssertGreaterThan(a.systems.dice, 5, "The flight should have used shots and drills")
    }
    func testRecordingReplaysExactlyAfterAFileRoundTrip() throws {
        let (sim, made) = busyFlight(record: true), recording = try XCTUnwrap(made)
        XCTAssertEqual(recording.frames.count, 2400); XCTAssertGreaterThan(recording.commands.count, 100)
        let copy = try JSONDecoder().decode(FlightRecording.self, from: JSONEncoder().encode(recording))
        XCTAssertEqual(copy, recording); XCTAssertTrue(copy.verify())
        XCTAssertEqual(copy.replay().snapshot, sim.snapshot)
        // A changed command gives another flight, so the check means something.
        var forged = copy
        forged.commands.removeAll { if case .throttle = $0.record.command { true } else { false } }
        XCTAssertFalse(forged.verify())
    }
    func testRecordingWaitsForQueuedCommands() throws {
        let sim = Simulation()
        sim.submit(.throttle(0.5))
        sim.startRecording()
        for _ in 0..<30 { sim.step(realSeconds: 1 / 60) }
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertEqual(r.commands.count, 1); XCTAssertTrue(r.verify())
    }
    func testSnapshotCarriesOnMidBurn() throws {
        let a = Simulation()
        a.issue(.newFlight(.fullSystems)); a.issue(.transfer(.moon)); a.issue(.warp(1000))
        for _ in 0..<900 { a.step(realSeconds: 1 / 60) }
        let b = Simulation(snapshot: try JSONDecoder().decode(SimulationSnapshot.self, from: JSONEncoder().encode(a.snapshot)))
        for _ in 0..<900 { a.step(realSeconds: 1 / 60); b.step(realSeconds: 1 / 60) }
        XCTAssertEqual(a.snapshot, b.snapshot)
    }
    func testQueueKeepsOneOrder() {
        let sim = Simulation(), t = sim.time
        sim.submit(.warp(5), from: .crew, at: t + 0.01); sim.submit(.warp(10), at: t); sim.submit(.warp(50), at: t)
        sim.step(realSeconds: 1 / 60)
        XCTAssertEqual(sim.requestedWarp, 50, "Same time: the later arrival counts last")
        sim.step(realSeconds: 1 / 60)
        XCTAssertEqual(sim.requestedWarp, 5, "A command stamped for later waits for its time")
        XCTAssertEqual(sim.journal.map(\.record.source), [.player, .player, .crew])
    }
    func testCommandsAreRefusedWithAReason() {
        let sim = Simulation()
        func refused(_ c: ShipCommand, line: UInt = #line) { if case .refused(let why) = sim.issue(c) { XCTAssertTrue(why.hasSuffix("."), line: line) } else { XCTFail("\(c) was accepted", line: line) } }
        for c in [ShipCommand.executeNode, .transfer(.earth), .radiators(0), .radar(true), .launchDrone, .isolate(.tanks, true), .repair(.tanks), .damageDrill, .fire(mount: "dorsal"), .hold(.contact), .track(UUID())] { refused(c) }
        XCTAssertTrue(sim.issue(.transfer(.moon)).isApplied)
        refused(.throttle(1)); refused(.hold(.prograde))
        XCTAssertTrue(sim.issue(.abortTransfer).isApplied)
        XCTAssertTrue(sim.issue(.throttle(0.4)).isApplied); XCTAssertEqual(sim.ship.throttle, 0.4)
        refused(.throttle(.nan)); XCTAssertEqual(sim.ship.throttle, 0.4)
    }
    func testCommandsWorkWhilePaused() {
        let sim = Simulation(), t = sim.time
        sim.submit(.pause(true)); sim.step(realSeconds: 0.05)
        sim.submit(.target(.mars)); sim.step(realSeconds: 0.05)
        XCTAssertTrue(sim.isPaused); XCTAssertEqual(sim.target, .mars); XCTAssertEqual(sim.time, t)
    }
    func testAutopilotUsesTheSamePath() {
        let sim = Simulation()
        sim.issue(.newFlight(.fullSystems)); sim.issue(.radiators(0))
        sim.issue(.transfer(.moon)); sim.issue(.warp(1000))
        XCTAssertEqual(sim.systems.thermal.command, 1, "The autopilot extends the radiators first")
        var n = 0
        while sim.transfer != nil, n < 40_000 { sim.step(realSeconds: 1 / 60); n += 1 }
        XCTAssertEqual(sim.ship.reference, .moon); XCTAssertEqual(sim.requestedWarp, 1)
        XCTAssertTrue(sim.journal.contains { $0.record.source == .autopilot && $0.record.command == .hold(.stabilize) })
    }
    func testCrewStationsFlyThroughTheSameQueue() throws {
        let sim = Simulation(), crew = LocalCoopSession(), pilot = UUID(), engineer = UUID()
        sim.issue(.newFlight(.fullSystems))
        crew.join(pilot, as: [.pilot]); crew.join(engineer, as: [.engineering, .tactical])
        func send(_ who: UUID, _ n: Int, _ c: CrewControl, _ v: [Double]) throws { try crew.submit(CrewCommand(sender: who, sequence: n, time: sim.time, control: c, values: v)) }
        try send(pilot, 0, .throttle, [0.5]); try send(pilot, 1, .attitude, [Double(AttitudeHold.allCases.firstIndex(of: .prograde)!)])
        try send(engineer, 0, .radiators, [0]); try send(engineer, 1, .target, [Double(BodyID.allCases.firstIndex(of: .mars)!)])
        try send(engineer, 2, .powerRouting, [Double(Compartment.allCases.firstIndex(of: .tanks)!), 1]); try send(pilot, 2, .warp, [10])
        sim.submit(crew); sim.step(realSeconds: 1 / 60)
        XCTAssertEqual(sim.ship.throttle, 0.5); XCTAssertEqual(sim.hold, .prograde); XCTAssertEqual(sim.systems.thermal.command, 0); XCTAssertEqual(sim.target, .mars)
        XCTAssertTrue(sim.systems.damage[.tanks].isIsolated); XCTAssertEqual(sim.requestedWarp, 10)
        XCTAssertEqual(Set(sim.journal.filter { $0.record.source == .crew }.compactMap(\.record.sender)), [pilot, engineer])
    }
    func testCrewValuesAreChecked() {
        func command(_ c: CrewControl, _ v: [Double]) -> ShipCommand? { CrewCommand(sender: UUID(), sequence: 0, time: .campaignStart, control: c, values: v).shipCommand }
        XCTAssertNil(command(.throttle, [])); XCTAssertNil(command(.throttle, [.nan])); XCTAssertNil(command(.target, [900])); XCTAssertNil(command(.target, [-1])); XCTAssertNil(command(.attitude, [1, 2])); XCTAssertNil(command(.maneuverPlan, [1]))
        XCTAssertEqual(command(.attitude, [3, 0, 0]), .steer(FlightInput(rotation: Vec3(1, 0, 0))))
        for c in CrewControl.allCases { XCTAssertNotNil(command(c, c == .maneuverPlan ? [0, 1, 0, 0] : [1])) }
    }
    func testExtensionsUseTheNewCommands() {
        final class Probe: SimulationExtension {
            let identifier = "p"; var send: [ExtensionCommand] = []
            func handle(_ event: SimulationEvent) {}
            func step(seconds: Double, simulation: Simulation) -> [ExtensionCommand] { defer { send = [] }; return send }
        }
        let sim = Simulation(), p = Probe()
        sim.issue(.newFlight(.fullSystems)); sim.extensions.register(p)
        var c = Traffic.drone(number: 9, ship: sim.ship.local, reference: .earth, at: sim.time); c.name = "Guest"
        p.send = [.spawn(c), .addHeat(2.4e9), .damage(ImpactReport(energy: 2e9, direction: Vec3(1, 0, 0), kind: .railgun, compartment: .avionics)), .command(.throttle(0.3))]
        let heat = sim.ship.radiatorTemperature
        sim.step(realSeconds: 1 / 60); sim.step(realSeconds: 1 / 60)
        XCTAssertTrue(sim.systems.contacts.contains { $0.name == "Guest" }); XCTAssertGreaterThan(sim.ship.radiatorTemperature, heat + 90)
        XCTAssertLessThan(sim.systems.damage[.avionics].integrity, 0.2); XCTAssertEqual(sim.ship.throttle, 0.3)
        p.send = [.remove(c.id)]; sim.step(realSeconds: 1 / 60)
        XCTAssertFalse(sim.systems.contacts.contains { $0.name == "Guest" })
    }

    // MARK: Saves

    /// Written by the 1.0.0 code itself, together with the state it reached after another 300 frames.
    private let oldSave = #"""
    {"ship":{"angularVelocity":[0,-0.000943004808246005,0.00047371803234626486],"attitude":[-0.13770431751535112,0.5559539593087238,-0.8156640274140464,-0.08151632014071038],"local":{"position":[-80.1672421102105,6766.441933475855,656.1744045496372],"velocity":[-7.7538348908680925,-0.16991384017298508,2.576085775726655]},"propellant":639392.9282743717,"radiatorTemperature":1232.4818729856293,"reference":"earth","throttle":0.62},"target":"mars","time":{"seconds":17338845854.999557}}
    """#
    private let oldResult = #"""
    {"ship":{"angularVelocity":[0,0,0],"attitude":[-0.13770431751535112,0.5559539593087238,-0.8156640274140464,-0.08151632014071038],"local":{"position":[6714.861418661507,-3807.6301976451796,-2598.7549825251826],"velocity":[2.4244529910577888,6.440650365928022,-0.2113534295813037]},"propellant":639392.9282743717,"radiatorTemperature":378.5658048658687,"reference":"earth","throttle":0},"target":"mars","time":{"seconds":17338850854.99994}}
    """#

    func testSaveFromVersion1OpensAndFliesTheSame() throws {
        let save = try JSONDecoder().decode(SavedFlight.self, from: Data(oldSave.utf8)), expected = try JSONDecoder().decode(SavedFlight.self, from: Data(oldResult.utf8))
        XCTAssertNil(save.systems)
        let sim = Simulation()
        sim.issue(.newFlight(.fullSystems)); sim.issue(.damageDrill)
        sim.restore(save)
        XCTAssertEqual(sim.systems, FlightSystems()); XCTAssertEqual(sim.systems.rules, .freeFlight); XCTAssertEqual(sim.performance, sim.specification)
        XCTAssertEqual(sim.systems.thermal.deployment, 1); XCTAssertTrue(sim.systems.damage.isPristine)
        // Free Flight gives the very same numbers as 1.0.0.
        sim.requestedWarp = 1000; sim.setThrottle(0)
        for _ in 0..<300 { sim.step(realSeconds: 1.0 / 60) }
        XCTAssertEqual(sim.ship, expected.ship); XCTAssertEqual(sim.time, expected.time); XCTAssertEqual(sim.target, expected.target)
    }
    func testNewSaveKeepsSystemsAndOldReadersStillOpenIt() throws {
        let sim = busyFlight(record: false).0, data = try JSONEncoder().encode(sim.saved)
        let other = Simulation()
        other.restore(try JSONDecoder().decode(SavedFlight.self, from: data))
        XCTAssertEqual(other.systems, sim.systems); XCTAssertEqual(other.ship, sim.ship)
        // What 1.0.0 reads: time, ship and target, with everything else ignored.
        struct Version1: Decodable { var time: SimulationTime; var ship: ShipState; var target: BodyID }
        XCTAssertEqual(try JSONDecoder().decode(Version1.self, from: data).ship, sim.ship)
    }
    func testPartialSystemsFillInDefaults() throws {
        let s = try JSONDecoder().decode(FlightSystems.self, from: Data(#"{"rules":"fullSystems","thermal":{"deployment":0.4},"damage":{"parts":{"tanks":{"integrity":0.5,"isIsolated":false}}}}"#.utf8))
        XCTAssertEqual(s.rules, .fullSystems); XCTAssertEqual(s.thermal.command, 0.4); XCTAssertEqual(s.damage[.tanks].integrity, 0.5); XCTAssertEqual(s.damage.spares, ShipDamage.fullSpares); XCTAssertEqual(s.damage[.reactor].integrity, 1)
    }
    func testChangingRulesBothWays() {
        let sim = Simulation()
        sim.issue(.rules(.fullSystems))
        XCTAssertFalse(sim.systems.contacts.isEmpty)
        sim.issue(.damageDrill)
        let hurt = sim.systems.damage
        sim.issue(.rules(.hardcore))
        XCTAssertEqual(sim.systems.damage, hurt, "Hardcore keeps the ship as it is")
        sim.issue(.rules(.freeFlight))
        XCTAssertTrue(sim.systems.damage.isPristine); XCTAssertTrue(sim.systems.contacts.isEmpty); XCTAssertEqual(sim.performance, sim.specification)
    }
}
