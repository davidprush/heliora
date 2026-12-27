import AppKit
import HelioraAudio
import HelioraCore
import HelioraInput
import simd
import XCTest
@testable import HelioraMetal
@testable import HelioraMLX
@testable import HelioraUI

/// Entries, solar wind, vents, aerobraking, the flight deck's screens and walks outside, as 1.9.0 adds them.
final class ImmersionTests: XCTestCase {
    private func gpuAllowed() throws { try XCTSkipUnless(ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1", "Set HELIORA_GPU_PARITY=1 to run MLX."); _ = try MLXComputeBackend() }
    private let load = Aerodynamics.loading(mass: 420_000, angle: 40)

    // MARK: Glass

    func testPanelsAreTheSystemsHUDGlass() {
        let v = GlassPane.pane()
        XCTAssertEqual(v.material, .hudWindow); XCTAssertEqual(v.state, .active); XCTAssertEqual(v.blendingMode, .withinWindow); XCTAssertNil(v.hitTest(.zero), "Presses go to the buttons on the glass.")
        XCTAssertEqual(GlassPane.mask(12).capInsets.top, 12)
    }
    func testStillGlassSoftensThePicture() throws {
        let c = try XCTUnwrap(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 400, height: 200)); c.setFillColor(.white); c.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        let i = try XCTUnwrap(StillGlass.blur(try XCTUnwrap(c.makeImage()))), b = NSBitmapImageRep(cgImage: i)
        XCTAssertEqual(i.width, 100); XCTAssertEqual(i.height, 50)
        let middle = try XCTUnwrap(b.colorAt(x: 50, y: 25)).brightnessComponent, left = try XCTUnwrap(b.colorAt(x: 2, y: 25)).brightnessComponent
        XCTAssertGreaterThan(middle, 0.2); XCTAssertLessThan(middle, 0.85); XCTAssertLessThan(left, 0.1)
    }

    // MARK: Entry

    func testShockConeAndShockLayerFollowTheRules() {
        XCTAssertEqual(EntryReadout.cone(mach: 2), 30, accuracy: 1e-9); XCTAssertEqual(EntryReadout.cone(mach: 0.7), 90)
        XCTAssertEqual(EntryReadout.shockLayer(mach: 1, air: 220), 260, accuracy: 6)
        let hot = EntryReadout.shockLayer(mach: 25, air: 220); XCTAssertGreaterThan(hot, 8000); XCTAssertLessThan(hot, 14_000)
        XCTAssertGreaterThan(EntryFlow(mach: 2, density: 1e-3, heating: 0).standoff, EntryFlow(mach: 20, density: 1e-3, heating: 0).standoff, "Fast air presses the shock onto the hull.")
    }
    func testNoAirMeansNoEntry() {
        let sim = Simulation(); sim.issue(.place(.moon, altitude: 40)); sim.step(realSeconds: 0.05)
        XCTAssertEqual(EntryReadout(sim), EntryReadout()); XCTAssertEqual(EntryFlow(mach: 0, density: 0, heating: 0).level, 0); XCTAssertEqual(CabinMotion.shake(sim), 0)
    }
    func testEntryFlightsHeatUpAndSlowDown() throws {
        for id in [BodyID.earth, .mars, .titan, .venus] {
            let f = try XCTUnwrap(SkimFlight.entry(id), id.name), R = Catalog.body(id).radius
            XCTAssertGreaterThan(f.lowest, 1, id.name); let old = Simulation().ship, a = f.ship(at: 1, like: old).local, b = f.ship(at: f.seconds - 1, like: old).local
            XCTAssertGreaterThan(a.position.length, b.position.length, id.name); XCTAssertLessThan(b.velocity.length, a.velocity.length, id.name); XCTAssertLessThan(a.position.length - R, AtmosphereProfile.of(id)!.top + 1, id.name)
        }
    }
    func testEntryPresetsShowTheHeat() {
        for p in ExplorationPreset.allCases where p.isEntry {
            let m = AppModel(still: true); m.explore(p); m.holdScene(at: 70)
            let e = EntryReadout(m.active)
            XCTAssertEqual(e.regime, .hypersonic, p.title); XCTAssertGreaterThan(e.mach, 8, p.title); XCTAssertGreaterThan(e.pressure, 0.05, p.title); XCTAssertGreaterThan(e.gas, e.wall, p.title); XCTAssertGreaterThan(e.braking, 0, p.title); XCTAssertLessThan(e.cone, 8, p.title)
            XCTAssertEqual(m.cockpitPages, [.attitude, .thermal, .propulsion], p.title)
            m.returnToFlight(); XCTAssertEqual(m.cockpitPages, CockpitPage.standard, "The entry's screens end with it.")
        }
    }

    // MARK: Solar wind and vents

    func testSolarWindLooksLikeTheRealOne() {
        let start = SimulationTime.campaignStart.seconds; var speeds: [Double] = [], dense: [Double] = [], storms = 0
        for h in 0..<2400 { let w = SolarWind.at(Vec3(Astro.au, 0, 0), time: SimulationTime(seconds: start + Double(h) * 3600)); speeds.append(w.speed); dense.append(w.density); if w.isStorm { storms += 1 }; XCTAssertTrue((0...1).contains(w.activity)); XCTAssertTrue((0...9).contains(w.kp)) }
        let mean = speeds.reduce(0, +) / 2400; XCTAssertGreaterThan(mean, 350); XCTAssertLessThan(mean, 600); XCTAssertGreaterThan(speeds.min()!, 250); XCTAssertLessThan(speeds.max()!, 1100)
        let d = dense.reduce(0, +) / 2400; XCTAssertGreaterThan(d, 3); XCTAssertLessThan(d, 12); XCTAssertGreaterThan(storms, 20); XCTAssertLessThan(storms, 1000)
        let t = SimulationTime.campaignStart; XCTAssertLessThan(SolarWind.at(Vec3(5.2 * Astro.au, 0, 0), time: t).density, 2, "It thins out on the way to Jupiter.")
        XCTAssertEqual(SolarWind.at(Vec3(Astro.au, 0, 0), time: t), SolarWind.at(Vec3(Astro.au, 0, 0), time: t))
    }
    func testAStrongWindOpensTheOval() throws {
        var calm = SolarWind.at(Vec3(Astro.au, 0, 0), time: .campaignStart), storm = calm; calm.activity = 0.1; storm.activity = 0.95
        let q = Catalog.body(.earth).orientation(at: .campaignStart), c = Vec3(0, 0, 20_000), s = Vec3(1, 0, 0)
        let a = try XCTUnwrap(SkyEffects.aurora(.earth, center: c, radius: 6371, orientation: q, sun: s, wind: calm)), b = try XCTUnwrap(SkyEffects.aurora(.earth, center: c, radius: 6371, orientation: q, sun: s, wind: storm))
        XCTAssertNotEqual(String(describing: a), String(describing: b)); XCTAssertNil(SkyEffects.aurora(.mars, center: c, radius: 3390, orientation: q, sun: s))
    }
    func testVentsThrowAsHighAsTheyShould() throws {
        for id in [BodyID.io, .enceladus] { let v = Vent.of(id); XCTAssertEqual(v.reduce(0) { $0 + $1.share }, 1, accuracy: 1e-9); for x in v { XCTAssertEqual(x.direction.length, 1, accuracy: 1e-12); if id == .enceladus { XCTAssertLessThan(x.latitude, -70) } } }
        let pele = try XCTUnwrap(Vent.of(.io).first { $0.name == "Pele" }), high = try XCTUnwrap(pele.reach(on: .io)); XCTAssertGreaterThan(high, 250); XCTAssertLessThan(high, 450)
        XCTAssertTrue(Vent.of(.enceladus).allSatisfy { $0.reach(on: .enceladus).map { $0 > 100 } ?? true }); XCTAssertTrue(Vent.of(.enceladus).contains { $0.reach(on: .enceladus) == nil }, "Some ice gets away and feeds the E ring."); XCTAssertTrue(Vent.of(.mars).isEmpty)
    }

    // MARK: Aerobraking

    func testAerobrakeFieldRunsFromFallsToFliesPast() throws {
        for id in AerobrakeRequest.worlds {
            let s = CPUAerobrakeSolver().solve(AerobrakeRequest(id, loading: load)), row = s.row(speed: id == .venus ? 5.9 : 3)   // The air of Venus is so thick that it holds slow ships at any height.
            XCTAssertEqual(s.cells.count, 128 * 96); XCTAssertTrue(s.cells.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite })
            let o = (0..<128).map { AerobrakeResult.outcome(s.cell($0, row)) }
            XCTAssertEqual(o.first, .falls, id.name); XCTAssertEqual(o.last, .escapes, id.name); XCTAssertTrue(o.contains(.captured), id.name)
            XCTAssertEqual(zip(o, o.dropFirst()).filter { $0 != $1 }.count, 2, "\(id.name): down, then into an orbit, then past.")
            let c = try XCTUnwrap(s.corridor(row: s.row(speed: 3)), id.name); XCTAssertGreaterThan(c.upperBound - c.lowerBound, 0.3)
        }
    }
    func testAerobrakeFieldAgreesWithTheExactPass() {
        for id in AerobrakeRequest.worlds {
            let r = AerobrakeRequest(id, loading: load, columns: 24, rows: 12), s = CPUAerobrakeSolver().solve(r); var checked = 0
            for j in 0..<12 { for i in 0..<24 {
                let c = s.cell(i, j), p = AerobrakePass(id, height: r.heights[i], excess: r.speeds[j], loading: load)
                guard AerobrakeResult.outcome(c) == .captured, p.outcome == .captured, Double(c.x) < 30 * Catalog.body(id).radius else { continue }
                XCTAssertEqual(Double(c.x), p.high - Catalog.body(id).radius, accuracy: 25 + 0.04 * p.high, id.name); XCTAssertEqual(Double(c.y), p.peakPressure, accuracy: 0.02 * p.peakPressure + 0.01); XCTAssertEqual(Double(c.z), p.peakHeating, accuracy: 0.02 * p.peakHeating + 0.01); checked += 1
            } }
            XCTAssertGreaterThan(checked, 4, id.name)
        }
    }
    func testAPassKeepsItsEnergyBooks() {
        let past = AerobrakePass(.mars, height: 125, excess: 3, loading: load); XCTAssertEqual(past.outcome, .escapes); XCTAssertLessThan(past.saved, 0.02, "High over the air almost nothing is lost.")
        XCTAssertEqual(past.lowest, 125, accuracy: 1.5)
        let deep = AerobrakePass(.mars, height: 20, excess: 3, loading: load); XCTAssertEqual(deep.outcome, .falls)
    }
    func testAerobrakeDeskPlansAndFliesTheArrival() throws {
        let m = AppModel(still: true); m.setAerobrake(world: .mars, excess: 3)
        let p = try XCTUnwrap(m.aero.pass), way = try XCTUnwrap(m.aero.way), R = Catalog.body(.mars).radius
        XCTAssertEqual(p.outcome, .captured); XCTAssertGreaterThan(way.count, 1); XCTAssertGreaterThan(way.days, 0); XCTAssertLessThan(way.trim, p.saved, "Air saves more than the trims cost.")
        m.flyAerobrake()
        let sim = m.simulation; XCTAssertEqual(sim.ship.reference, .mars); XCTAssertFalse(sim.orbit.isBound); XCTAssertEqual(m.deck, .flight)
        var low = 1e9, step = 0
        while step < 72_000 { sim.advance(by: 1.0 / 60); step += 1; let h = sim.ship.local.position.length - R; low = min(low, h); if step > 6000, h > p.samples[0].height + 5 { break } }
        XCTAssertTrue(sim.orbit.isBound, "The air has caught the ship."); XCTAssertEqual(low, p.lowest, accuracy: 4)
        XCTAssertEqual(sim.orbit.apoapsis / p.high, 1, accuracy: 0.6)
    }
    func testMLXAerobrakeMatchesTheCPU() throws {
        try gpuAllowed()
        let solver = MLXAerobrakeSolver()
        for id in AerobrakeRequest.worlds {
            let r = AerobrakeRequest(id, loading: load), g = try solver.solve(r), c = CPUAerobrakeSolver().solve(r); var off = 0
            for (a, b) in zip(g.cells, c.cells) { if AerobrakeResult.outcome(a) != AerobrakeResult.outcome(b) || abs(a.y - b.y) > 0.02 + 0.02 * b.y || (b.x > 0 && b.x < 100_000 && abs(a.x - b.x) > 20 + 0.03 * b.x) { off += 1 } }
            XCTAssertLessThan(off, g.cells.count / 100, id.name); XCTAssertTrue(g.usesGPU)
        }
        let t = try solver.solve(AerobrakeRequest(.mars, loading: load)); print("MLX aerobraking: \(t.request.evaluations) arrivals in", String(format: "%.2f ms", t.milliseconds)); XCTAssertLessThan(t.milliseconds, 60)
    }

    // MARK: Flight deck

    func testScreensTurnWithoutShowingAPageTwice() {
        var p = CockpitPage.standard, seen = Set<CockpitPage>()
        for n in 0..<30 { p = CockpitPage.cycled(p, screen: n % 3); XCTAssertEqual(Set(p).count, 3); seen.formUnion(p) }
        XCTAssertEqual(seen, Set(CockpitPage.allCases)); XCTAssertEqual(CockpitPage.cycled(p, screen: 7), p)
    }
    func testAPressOnTheGlassTurnsThatScreen() {
        let m = AppModel(still: true); m.chooseCamera(.cockpit)
        var hit: [Int: Int] = [:]; let rig = m.fitted(m.flightCamera, CGSize(width: 1280, height: 800))
        for x in stride(from: 5.0, to: 1280, by: 10) { for y in stride(from: 5.0, to: 800, by: 10) { if let i = CockpitFit.screen(at: SIMD2(x / 1280, y / 800), aspect: 1.6, rig: rig) { hit[i, default: 0] += 1 } } }
        XCTAssertEqual(Set(hit.keys), [0, 1, 2]); XCTAssertTrue(hit.values.allSatisfy { $0 > 20 }, "\(hit)")
        let was = m.simulation.snapshot
        m.perform(.pagePort); m.perform(.pageStarboard); XCTAssertNotEqual(m.cockpitPages, CockpitPage.standard); XCTAssertEqual(m.simulation.snapshot, was, "Screens change nothing in the flight.")
        m.chooseCamera(.chase); let p = m.cockpitPages; m.perform(.pageMiddle); XCTAssertEqual(m.cockpitPages, p)
    }
    func testTheHeadStaysNearTheSeatAndComesToRest() {
        var c = CabinMotion(); XCTAssertTrue(c.isStill)
        for _ in 0..<600 { c.step(1.0 / 60, load: Vec3(40, 10, -20), shake: 1); XCTAssertLessThanOrEqual(c.offset.length, CabinMotion.most + 1e-9); XCTAssertLessThan(c.eye.length, 0.02) }
        XCTAssertLessThan(c.offset.x, 0, "Thrust presses the crew back.")
        for _ in 0..<1200 { c.step(1.0 / 60, load: .zero, shake: 0) }; XCTAssertTrue(c.isStill)
    }
    func testNewKeysAreTheirOwn() {
        let m = AppModel(still: true), was = m.simulation.snapshot
        XCTAssertFalse(m.isSoundOn); m.perform(.mute); XCTAssertTrue(m.isSoundOn); m.perform(.mute); XCTAssertFalse(m.isSoundOn); XCTAssertEqual(m.simulation.snapshot, was)
    }
    func testSettingsOfEarlierVersionsGetTheNewOnes() throws {
        var s = AppSettings(); s.cockpitPages = [.machine, .thermal, .orbit]; s.graphics.cabinMotion = false
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any]), g = try XCTUnwrap(old["graphics"] as? [String: Any])
        g["cabinMotion"] = nil; old["graphics"] = g; old["cockpitPages"] = nil
        var read = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old)); XCTAssertTrue(read.graphics.cabinMotion); XCTAssertEqual(read.cockpitPages, CockpitPage.standard)
        for bad in [["orbit", "orbit", "thermal"], ["orbit"], ["radar", "orbit", "thermal"]] { old["cockpitPages"] = bad; read = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: old)); XCTAssertEqual(read.cockpitPages, CockpitPage.standard) }
    }

    // MARK: Outside

    func testWalkingCoversTheGroundItSays() throws {
        let p = try XCTUnwrap(Landmark.all.first { $0.body == .mars }), d = SurfacePoint(p).direction
        for (mode, fast) in [(Excursion.Mode.walk, false), (.rover, false), (.rover, true)] {
            var e = try XCTUnwrap(Excursion(.mars, at: d, heading: 0.6, mode: mode))
            for _ in 0..<1200 { e.step(1.0 / 60, drive: [1, 0], fast: fast) }
            XCTAssertEqual(e.distance(to: d), e.travelled, accuracy: 2 + e.travelled * 0.01); XCTAssertGreaterThan(e.travelled, mode == .walk ? 35 : 250)
            let g = try XCTUnwrap(GroundModel.of(.mars)), over = (e.eye.position.length - Catalog.body(.mars).radius - g.height(e.place)) * 1000; XCTAssertGreaterThan(over, 1); XCTAssertLessThan(over, 6)
            for _ in 0..<900 { e.step(1.0 / 60, drive: .zero) }; XCTAssertLessThan(e.speed, 0.1)
        }
        XCTAssertNil(Excursion(.jupiter, at: d, heading: 0), "There is no ground on Jupiter.")
    }
    func testJumpsReachHigherOnTheMoon() throws {
        func high(_ id: BodyID) throws -> Double { var e = try XCTUnwrap(Excursion(id, at: Vec3(1, 0.1, 0.2), heading: 0)), top = 0.0; e.jump(); for _ in 0..<1200 { e.step(1.0 / 60, drive: .zero); top = max(top, e.hop) }; XCTAssertEqual(e.hop, 0); return top }
        let moon = try high(.moon), earth = try high(.earth); XCTAssertEqual(moon / earth, 6, accuracy: 0.7); XCTAssertEqual(moon, 2.7 * 2.7 / 2 / 1.62, accuracy: 0.1)
    }
    func testGoingOutsideLeavesTheShipAlone() throws {
        let m = AppModel(still: true); m.goOutside(); XCTAssertFalse(m.isOutside, "Not from orbit.")
        let p = try XCTUnwrap(Landmark.all.first { $0.body == .moon }); m.goOutside(.walk, at: p)
        XCTAssertTrue(m.isOutside); XCTAssertNotNil(m.outsidePose)
        let was = m.simulation.snapshot
        for _ in 0..<120 { m.stepOutside(1.0 / 60, forward: 1, right: 0, turn: 0.3, fast: false) }
        m.chooseOutside(.rover); m.jumpOutside(); XCTAssertGreaterThan(m.excursion!.travelled, 2); XCTAssertEqual(m.simulation.snapshot, was)
        m.goInside(); XCTAssertFalse(m.isOutside); XCTAssertNil(m.outsidePose); XCTAssertEqual(m.simulation.snapshot, was)
    }
    func testStationsReadLikeTheRealPlaces() throws {
        let sky = EphemerisSnapshot(time: .campaignStart), t = SimulationTime.campaignStart
        func at(_ id: BodyID, _ d: Vec3 = Vec3(1, 0, 0)) -> SurfaceStation { SurfaceStation(id, at: d.normalizedOrZero, time: t, sky: sky) }
        XCTAssertEqual(at(.earth).gravity, 9.78, accuracy: 0.05); XCTAssertEqual(at(.mars).gravity, 3.71, accuracy: 0.06); XCTAssertEqual(at(.moon).gravity, 1.62, accuracy: 0.03)
        XCTAssertEqual(at(.venus).pressure, 92, accuracy: 25); XCTAssertEqual(at(.titan).pressure, 1.45, accuracy: 0.2); XCTAssertEqual(at(.moon).pressure, 0); XCTAssertLessThan(at(.mars).pressure, 0.02)
        XCTAssertEqual(at(.titan).temperature, 93.7, accuracy: 3); XCTAssertGreaterThan(at(.venus).temperature, 650)
        for k in 0..<12 { let a = Double(k) * .pi / 6, s = at(.moon, Vec3(cos(a), sin(a), 0.1)); XCTAssertTrue((90...405).contains(s.temperature)); XCTAssertTrue((-90...90).contains(s.sun)); if s.sun < -1 { XCTAssertEqual(s.temperature, 95, accuracy: 1) } }
    }
    func testPresetGroupsHoldEveryPreset() { for g in ExplorationPreset.Group.allCases { let n = ExplorationPreset.allCases.filter { $0.group == g }.count; XCTAssertGreaterThan(n, 4); XCTAssertLessThan(n, 11) } }
}
