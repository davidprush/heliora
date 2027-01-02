import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
@testable import HelioraUI
import ImageIO
import XCTest

final class Heliora116Tests: XCTestCase {
    // MARK: - Chip & Capability Detection

    func testHardwareProfileClassificationTable() {
        let highCaps = GPUCapabilities(gpuName: "Apple M5", hasApple7: true, hasApple8: true, hasApple9: true, hasApple10: true, hasMetal4: true, recommendedMaxWorkingSetBytes: 17 * 1024 * 1024 * 1024)
        let weakCaps = GPUCapabilities(gpuName: "Apple M5", hasApple7: true, hasApple8: false, hasApple9: false, hasApple10: false, hasMetal4: false, recommendedMaxWorkingSetBytes: 4 * 1024 * 1024 * 1024)
        let m1Caps = GPUCapabilities(gpuName: "Apple M1", hasApple7: true, hasApple8: false, hasApple9: false, hasApple10: false, hasMetal4: false, recommendedMaxWorkingSetBytes: 10 * 1024 * 1024 * 1024)
        let gb16: UInt64 = 16 * 1024 * 1024 * 1024
        let gb24: UInt64 = 24 * 1024 * 1024 * 1024
        let gb8: UInt64 = 8 * 1024 * 1024 * 1024

        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M1", physicalMemoryBytes: gb16, capabilities: m1Caps), .essential)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M1 Pro", physicalMemoryBytes: gb16, capabilities: m1Caps), .balanced)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M1 Max", physicalMemoryBytes: gb24, capabilities: m1Caps), .balanced)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M2", physicalMemoryBytes: gb16, capabilities: m1Caps), .balanced)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M3", physicalMemoryBytes: gb16, capabilities: highCaps), .balanced)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M4", physicalMemoryBytes: gb24, capabilities: highCaps), .balanced)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M5", physicalMemoryBytes: gb24, capabilities: highCaps), .high)
        // M5 lacking required capabilities falls back to Balanced
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M5", physicalMemoryBytes: gb24, capabilities: weakCaps), .balanced)
        // < 16 GB RAM always maps to Essential
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Apple M5", physicalMemoryBytes: gb8, capabilities: highCaps), .essential)
        // Unknown chip maps to Essential
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "Unknown Silicon", physicalMemoryBytes: gb24, capabilities: highCaps), .essential)
        XCTAssertEqual(HardwareProfile.classify(cpuBrand: "", physicalMemoryBytes: gb24, capabilities: highCaps), .essential)
    }

    // MARK: - 1.15.0 Settings Migration

    func testLegacy115SettingsMigration() throws {
        let legacyDefaultsJSON = """
        {
            "resolutionScale": 1.0,
            "atmosphere": "balanced",
            "bloom": 0.62,
            "samples": 4,
            "frameCap": 60,
            "compute": "automatic",
            "showEffects": true,
            "showParticles": true,
            "showFlightDeck": true,
            "showMachine": false,
            "cabinMotion": true,
            "showTrafficTransponders": true,
            "showCanopyEffects": true
        }
        """
        let migratedDefaults = try JSONDecoder().decode(GraphicsSettings.self, from: Data(legacyDefaultsJSON.utf8))
        XCTAssertEqual(migratedDefaults.qualityTier, .automatic)
        XCTAssertEqual(migratedDefaults.frameCapMode, .fps60)

        let legacyCustomJSON = """
        {
            "resolutionScale": 0.8,
            "atmosphere": "high",
            "bloom": 0.5,
            "samples": 2,
            "frameCap": 120,
            "compute": "cpu"
        }
        """
        let migratedCustom = try JSONDecoder().decode(GraphicsSettings.self, from: Data(legacyCustomJSON.utf8))
        XCTAssertEqual(migratedCustom.qualityTier, .custom)
        XCTAssertEqual(migratedCustom.resolutionScale, 0.8, accuracy: 1e-6)
        XCTAssertEqual(migratedCustom.atmosphere, .high)
        XCTAssertEqual(migratedCustom.samples, 2)
        XCTAssertEqual(migratedCustom.frameCapMode, .fps120)
    }

    // MARK: - Display Refresh Pacing

    func testDisplayPacingRules() {
        // Default 60 fps stays 60 even on 120 Hz display
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .fps60, displayMaxHz: 120, isM5OrNewer: true), 60)
        // Automatic chooses 120 on M5 + 120 Hz display, and 60 on 60 Hz display or M1
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .automatic, displayMaxHz: 120, isM5OrNewer: true), 120)
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .automatic, displayMaxHz: 60, isM5OrNewer: true), 60)
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .automatic, displayMaxHz: 120, isM5OrNewer: false), 60)
        // Saved 120 clamped to 60 on 60 Hz display
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .fps120, displayMaxHz: 60, isM5OrNewer: true), 60)
        // Low power mode & stepped-down hysteresis drop to 60; occluded drops to 15
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .automatic, displayMaxHz: 120, isM5OrNewer: true, lowPowerMode: true), 60)
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .automatic, displayMaxHz: 120, isM5OrNewer: true, steppedDownFrom120: true), 60)
        XCTAssertEqual(DisplayPacing.resolveTargetFPS(mode: .fps60, displayMaxHz: 60, isM5OrNewer: true, isOccluded: true), 15)
    }

    // MARK: - Pipeline Archive Invalidation

    func testPipelineArchiveKeyInvalidation() {
        let base = PipelineArchiveKey(osVersion: "27.3.1", gpuName: "Apple M5", shaderDigest: "abc123")
        let diffOS = PipelineArchiveKey(osVersion: "27.4.0", gpuName: "Apple M5", shaderDigest: "abc123")
        let diffGPU = PipelineArchiveKey(osVersion: "27.3.1", gpuName: "Apple M1", shaderDigest: "abc123")
        let diffShader = PipelineArchiveKey(osVersion: "27.3.1", gpuName: "Apple M5", shaderDigest: "def456")

        XCTAssertNotEqual(base.filename, diffOS.filename)
        XCTAssertNotEqual(base.filename, diffGPU.filename)
        XCTAssertNotEqual(base.filename, diffShader.filename)
        XCTAssertTrue(base.filename.hasPrefix("heliora-pipelines-"))
        XCTAssertTrue(base.filename.hasSuffix(".metallib.archive"))
    }

    // MARK: - Streaming Budgets & Adaptive Quality

    func testStreamingAndAdaptiveBudgets() {
        XCTAssertEqual(RenderQualityProfile.high.allowSceneDetailReduction, false)
        XCTAssertEqual(RenderQualityProfile.high.atmosphereSteps, 16)
        XCTAssertEqual(RenderQualityProfile.classic.allowSceneDetailReduction, true)
        XCTAssertLessThanOrEqual(RenderQualityProfile.essential.terrainCacheLimitBytes, 768 * 1024 * 1024)
        XCTAssertLessThanOrEqual(RenderQualityProfile.high.terrainCacheLimitBytes, 1280 * 1024 * 1024)
        XCTAssertEqual(StreamingBudget.m5.timeBudgetMs, 1.0, accuracy: 1e-6)
        XCTAssertEqual(StreamingBudget.m1.timeBudgetMs, 0.75, accuracy: 1e-6)

        var adaptive = AdaptiveQualityController()
        for _ in 0..<25 { adaptive.observe(frameMs: 18.0, budgetMs: 16.7, dt: 0.1) }
        XCTAssertLessThan(adaptive.scaleMultiplier, 1.0)
        XCTAssertGreaterThanOrEqual(adaptive.scaleMultiplier, 0.67)
        for _ in 0..<120 { adaptive.observe(frameMs: 9.0, budgetMs: 16.7, dt: 0.1) }
        XCTAssertEqual(adaptive.scaleMultiplier, 1.0, accuracy: 1e-6)
    }

    // MARK: - Expeditions

    func testExpeditionStartCompleteAndRestoreFlight() {
        XCTAssertEqual(ExpeditionDefinition.all.count, 3)
        let sim = Simulation()
        let saved = SavedFlight(time: sim.time, ship: sim.ship, target: sim.target)
        var session = ExpeditionSession()
        session.start(.earthToMoon, savingCurrentFlight: saved)
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.active?.id, .earthToMoon)
        XCTAssertFalse(session.allObjectivesComplete)

        for obj in session.objectives {
            session.completeObjective(obj.id)
        }
        XCTAssertTrue(session.allObjectivesComplete)
        let logEntry = session.finishAndRecord(crewSummary: "ISV Meridian")
        XCTAssertNotNil(logEntry)
        XCTAssertTrue(logEntry!.title.contains("Earth to the Moon"))
        XCTAssertTrue(session.completedIDs.contains(.earthToMoon))

        let restored = session.exit()
        XCTAssertFalse(session.isActive)
        XCTAssertEqual(restored?.time, saved.time)
        XCTAssertEqual(restored?.ship.reference, saved.ship.reference)
    }

    // MARK: - Photo Mode & Clean Metadata Export

    func testPhotoModeCoopFreezeAndCleanExport() throws {
        var photo = PhotoModeState()
        photo.enter(isCoopConnected: true, isHighTier: true)
        XCTAssertTrue(photo.isActive)
        XCTAssertTrue(photo.localCameraFrozenOnly)
        XCTAssertTrue(photo.highQualityExport)

        // Create a tiny synthetic 160x100 CGImage and export in 2.39:1
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 160 * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.1, green: 0.2, blue: 0.4, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
        let img = ctx.makeImage()!

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("heliora-photo-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let url1 = try PhotoExporter.exportCleanPNG(img, aspect: .cinemascope239, to: tmpDir, prefix: "TestPhoto")
        let url2 = try PhotoExporter.exportCleanPNG(img, aspect: .cinemascope239, to: tmpDir, prefix: "TestPhoto")
        XCTAssertNotEqual(url1.path, url2.path, "Exports must never overwrite existing files")

        let src = CGImageSourceCreateWithURL(url1 as CFURL, nil)!
        let props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]; XCTAssertNil(exif[kCGImagePropertyExifUserComment]); XCTAssertNil(exif[kCGImagePropertyExifDateTimeOriginal]); let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]; XCTAssertNil(tiff[kCGImagePropertyTIFFMake]); XCTAssertNil(tiff[kCGImagePropertyTIFFModel]); XCTAssertNil(tiff[kCGImagePropertyTIFFArtist]); XCTAssertNil(tiff[kCGImagePropertyTIFFSoftware])
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        XCTAssertNil(props[kCGImagePropertyIPTCDictionary])
        let outW = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let outH = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        XCTAssertEqual(outW, 160)
        XCTAssertEqual(outH, 67)
    }

    // MARK: - Stale Sweep Generation Rejection

    func testStaleSweepInvalidationAndStatus() {
        let desk = SweepDesk(CPUTrajectorySweeper())
        XCTAssertEqual(desk.generation, 0)
        XCTAssertEqual(desk.statusSummary, "Calculating…")
        desk.solver = CPUTrajectorySweeper()
        XCTAssertEqual(desk.generation, 1, "Changing solver must increment generation")
        desk.route = SweepRoute.featured[1]
        XCTAssertEqual(desk.generation, 2, "Changing route must increment generation")
        desk.runsAhead = true
        desk.drawsPlot = false
        desk.solve(from: ExplorationPreset.transferSweep.date, waits: true)
        // Launch an early sweep, then switch route before harvesting so the stale sweep is rejected.
        let prevGen = desk.generation
        desk.route = SweepRoute.featured[0]
        XCTAssertEqual(desk.generation, prevGen + 1)
        // Wait for background early sweep from the old generation to finish, then trigger harvest.
        Thread.sleep(forTimeInterval: 0.25)
        desk.runsAhead = false
        // Calling solve with runsAhead=true first harvests and drops the stale generation.
        desk.runsAhead = true
        desk.solve(from: ExplorationPreset.transferSweep.date, waits: true)
        XCTAssertGreaterThanOrEqual(desk.droppedStaleSweeps, 1, "Stale sweep from prior generation must be dropped")
        XCTAssertNil(desk.result, "Stale sweep result must not be applied")
        // Now solve synchronously for the current generation and confirm it applies cleanly.
        desk.invalidate()
        desk.runsAhead = false
        desk.solve(from: ExplorationPreset.transferSweep.date, waits: true)
        XCTAssertNotNil(desk.result)
        XCTAssertNotNil(desk.displayedTime)
        XCTAssertTrue(desk.statusSummary.hasPrefix("Current"))
        XCTAssertEqual(SelfCheckJSONReport.version, "1.16.0")
        XCTAssertEqual(SelfCheckJSONReport.build, 31)
    }

    func testPipelineRegistryCoversAllFramePathPipelines() throws {
        let renderer = try Renderer()
        try renderer.prewarm(samples: [4], includeSubsystems: true)
        XCTAssertGreaterThanOrEqual(renderer.pipelineRegistry.registeredRenderPipelines, 35, "All render pipelines must route through PipelineRegistry")
        XCTAssertGreaterThanOrEqual(renderer.pipelineRegistry.registeredComputePipelines, 10, "All compute pipelines must route through PipelineRegistry")
        XCTAssertEqual(renderer.framePathPipelineCompiles, 0, "Prewarmed renderer must have zero frame-path compiles")
        if let url = renderer.pipelineRegistry.archiveURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Binary archive must be serialized to disk")
        }
    }

    func testAdaptiveQualityAndStreamingBudgetAreWiredLive() throws {
        let model = AppModel(still: true)
        model.settings.graphics.qualityTier = .automatic
        let initialScale = model.activeRenderScale
        for _ in 0..<150 {
            model.recordLiveFrame(frameMs: 22.0, dt: 0.022)
        }
        XCTAssertLessThan(model.activeRenderScale, initialScale, "AdaptiveQualityController must lower live activeRenderScale under sustained pressure")

        let renderer = try Renderer()
        renderer.applyQualityProfile(.essential)
        XCTAssertEqual(renderer.activeStreamingBudget.maxPatchesPerFrame, RenderQualityProfile.essential.maxPatchesPerFrame)
        XCTAssertEqual(renderer.activeStreamingBudget.byteBudget, RenderQualityProfile.essential.streamingByteBudget)
        renderer.applyQualityProfile(.high)
        XCTAssertEqual(renderer.activeStreamingBudget.maxPatchesPerFrame, RenderQualityProfile.high.maxPatchesPerFrame)

        let mHigh = AppModel(still: true)
        mHigh.settings.graphics.qualityTier = .high
        mHigh.explore(.transferSweep); mHigh.holdScene(at: 0)
        for _ in 0..<180 { mHigh.playDeck(1.0 / 60) }
        let mEss = AppModel(still: true)
        mEss.settings.graphics.qualityTier = .essential
        mEss.explore(.transferSweep); mEss.holdScene(at: 0)
        for _ in 0..<180 { mEss.playDeck(1.0 / 60) }
        XCTAssertGreaterThan(mHigh.sweep.runs, mEss.sweep.runs, "High tier (1.0 Hz) must sweep more frequently than Essential tier (0.5 Hz)")
    }

    func testExpeditionSyncCueRoundTripAndReceiver() throws {
        let cue = ExpeditionSyncCue(expeditionID: .earthToMoon, stepIndex: 0, action: "start")
        let env = CoopEnvelope(kind: .expeditionCue, senderFingerprint: "host-fp", sessionID: "sess-1", sequence: 7, expeditionCue: cue)
        let wire = try env.encodeWire()
        let decoded = try CoopEnvelope.decodeWire(wire)
        XCTAssertEqual(decoded.kind, .expeditionCue)
        XCTAssertEqual(decoded.expeditionCue, cue)

        let viewer = AppModel(still: true, quiet: true)
        viewer.receiveExpeditionCue(cue, from: "host-fp")
        XCTAssertEqual(viewer.expeditionSession.active?.id, .earthToMoon)
        XCTAssertTrue(viewer.expeditionSession.isCoopViewer)
        XCTAssertEqual(viewer.lastExpeditionCue, cue)

        let exitCue = ExpeditionSyncCue(expeditionID: .earthToMoon, stepIndex: 0, action: "exit")
        viewer.receiveExpeditionCue(exitCue, from: "host-fp")
        XCTAssertNil(viewer.expeditionSession.active)
    }
}
