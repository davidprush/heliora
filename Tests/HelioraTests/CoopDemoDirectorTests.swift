import Foundation
@testable import HelioraCore
@testable import HelioraMetal
@testable import HelioraUI
import simd
import XCTest

final class CoopDemoDirectorTests: XCTestCase {

    // MARK: - 1. Multi-Mac LAN Co-Op Protocol, Roles, Convergence & Solo Offline Fallback

    func testCoopSyncFrameRoundTripAndChecksum() throws {
        var host = CoopFlightDeckState()
        host.localCallsign = "ISV Meridian"
        host.setLocalRole(.pilot)
        host.wingmanFormation = true

        let frame = host.buildFrame(
            simulationTime: 1200.5,
            referenceBody: .earth,
            shipPosition: Vec3(6900.0, 120.0, -45.0),
            shipVelocity: Vec3(0.0, 7.62, 0.14),
            throttle: 0.42,
            evaActive: false,
            roverDeployed: false
        )
        XCTAssertTrue(frame.verifyChecksum())
        XCTAssertEqual(frame.role, .pilot)
        XCTAssertEqual(frame.tick, 1)

        let data = try frame.encodePacket()
        let decoded = try CoopSyncFrame.decodePacket(data)
        XCTAssertEqual(decoded, frame)
        XCTAssertTrue(decoded.verifyChecksum())

        // Mutating a payload field invalidates the deterministic checksum
        var tampered = decoded
        tampered.throttle = 0.99
        XCTAssertFalse(tampered.verifyChecksum())
    }

    func testCoopDeterministicConvergenceAndSoloFallback() {
        var host = CoopFlightDeckState()
        var peer = CoopFlightDeckState()
        peer.localPeerID = "peer-wingman-2"
        peer.localCallsign = "ISV Horizon"
        peer.setLocalRole(.wingman)
        peer.wingmanFormation = true

        let peerFrame = peer.buildFrame(
            simulationTime: 420.0,
            referenceBody: .earth,
            shipPosition: Vec3(6880, 44, 12),
            shipVelocity: Vec3(0, 7.60, 0),
            throttle: 0.40,
            evaActive: false,
            roverDeployed: false
        )
        XCTAssertTrue(host.applyRemoteFrame(peerFrame))
        XCTAssertEqual(host.mode, .syncedLAN)
        XCTAssertTrue(host.wingmanFormation)
        XCTAssertEqual(host.lastChecksum, peerFrame.stateChecksum)
        XCTAssertEqual(host.peers.count, 2)
        XCTAssertTrue(host.peers.contains { $0.role == .wingman && $0.callsign == "ISV Horizon" })

        // Verify clean offline solo fallback
        host.enterSoloOffline()
        XCTAssertEqual(host.mode, .soloOffline)
        XCTAssertFalse(host.wingmanFormation)
        XCTAssertEqual(host.peers.count, 1)
        XCTAssertEqual(CoopFlightDeckState.bonjourServiceType, "_heliora-coop._tcp")
    }

    func testAllCoopRolesAreNonCombat() {
        XCTAssertEqual(CoopRole.allCases.count, 5)
        for role in CoopRole.allCases {
            let desc = role.responsibility.lowercased()
            XCTAssertFalse(desc.contains("weapon"))
            XCTAssertFalse(desc.contains("combat"))
            XCTAssertFalse(desc.contains("hostile"))
        }
    }

    // MARK: - 2. One-Click Demo Director Presets & Instant Reset

    func testDemoDirectorAllFourPresetsAndInstantReset() {
        XCTAssertEqual(DemoDirectorPreset.allCases.count, 5)
        var dir = DemoDirectorState()
        for preset in DemoDirectorPreset.allCases {
            dir.activate(preset)
            XCTAssertTrue(dir.isActive)
            XCTAssertEqual(dir.activePreset, preset)
            XCTAssertFalse(preset.narrationHeadline.isEmpty)
            XCTAssertFalse(preset.narrationBody.isEmpty)
            XCTAssertEqual(preset.highlights.count, 3)
        }
        let beforeResets = dir.resetCount
        dir.resetCurrent()
        XCTAssertEqual(dir.resetCount, beforeResets + 1)
        dir.stop()
        XCTAssertFalse(dir.isActive)
    }

    // MARK: - 3. Self-Check JSON Report Version 1.13.0 (Build 16) Purity

    func testSelfCheckJSONReportVersion1130Build16() throws {
        XCTAssertEqual(SelfCheckJSONReport.version, "1.14.0")
        XCTAssertEqual(SelfCheckJSONReport.build, 21)
        let jsonText = try SelfCheckJSONReport.encodeJSON(tabs: ["Flight Deck", "Solar Orrery"], elapsedSeconds: 12.34)
        let data = try XCTUnwrap(jsonText.data(using: .utf8))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["status"] as? String, "passed")
        XCTAssertEqual(obj["version"] as? String, "1.14.0")
        XCTAssertEqual(obj["build"] as? Int, 21)
        let subs = try XCTUnwrap(obj["subsystems"] as? [String: Any])
        XCTAssertEqual(subs["orbitToSurface"] as? Bool, true)
        XCTAssertEqual(subs["outerSystemTritonAndComet"] as? Bool, true)
        XCTAssertEqual(subs["flightPathReplay"] as? Bool, true)
        XCTAssertEqual(subs["lanCoopNonCombat"] as? Bool, true)
        XCTAssertEqual(subs["demoDirector"] as? Int, 5)
        XCTAssertEqual(subs["staging200Parked"] as? Bool, true)
    }
}
