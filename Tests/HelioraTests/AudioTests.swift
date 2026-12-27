import simd
import XCTest
@testable import HelioraAudio
@testable import HelioraCore

final class AudioTests: XCTestCase {
    private func render(_ v: any Voice, _ l: SoundLevels, seconds: Int = 1) -> [Float] {
        var out = [Float](repeating: 0, count: 48_000 * seconds)
        out.withUnsafeMutableBufferPointer { b in for i in stride(from: 0, to: b.count, by: 512) { v.render(into: UnsafeMutableBufferPointer(rebasing: b[i..<min(i + 512, b.count)]), sampleRate: 48_000, levels: l) } }
        return out
    }
    private func loudness(_ s: [Float]) -> Float { sqrt(s.map { $0 * $0 }.reduce(0, +) / Float(s.count)) }

    func testNoOutputDeviceIsSafe() {
        let s = Soundscape()
        XCTAssertFalse(s.start(outputAvailable: false)); XCTAssertFalse(s.isRunning)
        s.play(.arrival); s.update(SoundLevels(throttle: 1), engineDirection: [0, 0, 1], engineDistance: 50, thrusterDirection: [1, 0, 0]); s.stop()
        XCTAssertFalse(s.status.isEmpty)
    }
    func testVoicesFollowTheirLevelsAndNeverClip() {
        let loud = SoundLevels(throttle: 1, thrusters: 1, proximity: 1, heat: 1)
        for v in [TorchVoice(), ThrusterVoice(), CabinVoice()] as [any Voice] {
            let s = render(v, loud)
            XCTAssertTrue(s.allSatisfy { $0.isFinite && abs($0) <= 1 }); XCTAssertGreaterThan(loudness(s), 0.005)
        }
        XCTAssertLessThan(loudness(render(TorchVoice(), SoundLevels())), 1e-3); XCTAssertLessThan(loudness(render(ThrusterVoice(), SoundLevels())), 1e-3)
        XCTAssertGreaterThan(loudness(render(TorchVoice(), SoundLevels(throttle: 1))), loudness(render(TorchVoice(), SoundLevels(throttle: 0.2))))
    }
    func testEveryChimeSoundsAndEnds() {
        for c in Chime.allCases {
            let v = ChimeVoice()
            v.play(c)
            let s = render(v, SoundLevels(), seconds: 4)
            XCTAssertGreaterThan(loudness(Array(s.prefix(24_000))), 1e-3, c.rawValue); XCTAssertTrue(s.allSatisfy { abs($0) <= 1 })
            XCTAssertLessThan(loudness(Array(s.suffix(12_000))), 1e-4, c.rawValue)
        }
    }
    func testServoAndHullEffects() {
        XCTAssertGreaterThan(loudness(render(ServoVoice(), SoundLevels(servo: 1))), 0.01); XCTAssertLessThan(loudness(render(ServoVoice(), SoundLevels())), 1e-3)
        for e in HullEffect.allCases {
            let v = HullVoice()
            v.play(e)
            let s = render(v, SoundLevels(), seconds: 5)
            XCTAssertGreaterThan(loudness(Array(s.prefix(6000))), 1e-3, e.rawValue); XCTAssertTrue(s.allSatisfy { $0.isFinite && abs($0) <= 1 })
            XCTAssertLessThan(loudness(Array(s.suffix(12_000))), 1e-4, e.rawValue)
        }
    }
    func testSystemEventsHaveSounds() {
        let id = UUID()
        for (e, c) in [(SimulationEvent.thermalWarning, Chime.heatWarning), (.thermalCritical, .heatCritical), (.heatShutdown, .heatShutdown), (.compartmentDamaged(.tanks, .critical), .hullAlert), (.compartmentRepaired(.tanks), .repaired), (.trackAcquired(id), .contact), (.trackLocked(id), .contactLock), (.trackLost(id), .contactLost)] { XCTAssertEqual(Soundscape.chime(for: e), c) }
        XCTAssertEqual(Soundscape.effect(for: .shotFired(.railgun)), .railgun); XCTAssertEqual(Soundscape.effect(for: .compartmentDamaged(.tanks, .lost)), .impact); XCTAssertNil(Soundscape.effect(for: .thermalWarning))
    }
    func testAirMakesSoundOnlyWhereThereIsAir() {
        for v in [WindVoice(), EntryVoice()] as [any Voice] {
            XCTAssertLessThan(loudness(render(v, SoundLevels(throttle: 1))), 1e-4)
            let s = render(v, SoundLevels(wind: 1, entry: 1))
            XCTAssertGreaterThan(loudness(s), 0.02); XCTAssertTrue(s.allSatisfy { $0.isFinite && abs($0) <= 1 })
        }
        XCTAssertGreaterThan(loudness(render(WindVoice(), SoundLevels(wind: 0.9))), loudness(render(WindVoice(), SoundLevels(wind: 0.2))))
        XCTAssertEqual(Soundscape.air(pressure: 0, heating: 0).wind, 0); XCTAssertEqual(Soundscape.air(pressure: 0, heating: 0).entry, 0)
        XCTAssertGreaterThan(Soundscape.air(pressure: 10, heating: 0).wind, Soundscape.air(pressure: 1, heating: 0).wind)
        XCTAssertEqual(Soundscape.effect(for: .touchdown(1)), .touchdown)
        var a = AudioSettings(); a.isOn = true
        a.mode = .vacuum
        XCTAssertGreaterThan(a.gain(.air), 0)
    }
    func testSoundIsOffUntilItIsChosen() throws {
        var a = AudioSettings()
        XCTAssertFalse(a.isOn); for g in SoundGroup.allCases { XCTAssertEqual(a.gain(g), 0) }
        a.isOn = true; XCTAssertTrue(SoundGroup.allCases.contains { a.gain($0) > 0 })
        XCTAssertEqual(try JSONDecoder().decode(AudioSettings.self, from: JSONEncoder().encode(a)), a)
        // Settings of 1.8.0 have no switch. They open silent, with their levels kept.
        a.master = 0.3
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any]); old["isOn"] = nil
        let read = try JSONDecoder().decode(AudioSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertFalse(read.isOn); XCTAssertEqual(read.master, 0.3)
    }
    func testTheAirShuddersNearTheSpeedOfSound() {
        let calm = render(WindVoice(), SoundLevels(wind: 0.4), seconds: 2), rough = render(WindVoice(), SoundLevels(wind: 0.4, buffet: 1), seconds: 2)
        XCTAssertGreaterThan(loudness(rough), loudness(calm) * 1.05); XCTAssertTrue(rough.allSatisfy { $0.isFinite && abs($0) <= 1 })
    }
    func testVacuumSilencesOutsideSounds() {
        var a = AudioSettings(); a.isOn = true
        XCTAssertGreaterThan(a.gain(.exterior), 0)
        a.mode = .vacuum
        XCTAssertEqual(a.gain(.exterior), 0); XCTAssertGreaterThan(a.gain(.cabin), 0); XCTAssertGreaterThan(a.gain(.instruments), 0)
        a.master = 0
        for g in SoundGroup.allCases { XCTAssertEqual(a.gain(g), 0) }
    }
    func testEventsHaveChimes() { XCTAssertEqual(Soundscape.chime(for: .transferComplete(.mars)), .arrival); XCTAssertEqual(Soundscape.chime(for: .radiatorOverheat), .warning) }
}
