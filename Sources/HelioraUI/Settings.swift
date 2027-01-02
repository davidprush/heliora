import Foundation
import HelioraAudio
import HelioraCore
import HelioraInput
import HelioraMetal

public enum AtmosphereQuality: String, CaseIterable, Codable, Identifiable {
    case low, balanced, high, ultra
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    var steps: Int { switch self { case .low: 6; case .balanced: 10; case .high: 16; case .ultra: 28 } }
}

public struct GraphicsSettings: Codable, Hashable {
    /// Share of the display's own resolution, 0.5 to 1.
    public var qualityTier = QualityTierChoice.automatic
    public var frameCapMode = FrameCapMode.fps60
    public var resolutionScale = 1.0
    public var atmosphere = AtmosphereQuality.balanced
    public var bloom = 0.62
    public var samples = 4
    public var frameCap = 60
    public var compute = ComputePreference.automatic
    /// Ice jets and auroras.
    public var showEffects = true
    /// Ring ice, sparks, comet dust and belt rocks that fly on their own.
    public var showParticles = true
    /// The modelled flight deck around the cockpit camera.
    public var showFlightDeck = true
    /// The panel with the readings of Metal and MLX.
    public var showMachine = false
    /// The pilot's head gives a little under load.
    public var cabinMotion = true
    public var showTrafficTransponders = true
    public var showCanopyEffects = true
    public init() {}

    private enum CodingKeys: String, CodingKey { case qualityTier, frameCapMode, resolutionScale, atmosphere, bloom, samples, frameCap, compute, showEffects, showParticles, showFlightDeck, showMachine, cabinMotion, showTrafficTransponders, showCanopyEffects }
    /// Settings saved by an earlier version lack the newer keys, which then keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resolutionScale = try c.decode(Double.self, forKey: .resolutionScale); atmosphere = try c.decode(AtmosphereQuality.self, forKey: .atmosphere)
        bloom = try c.decode(Double.self, forKey: .bloom); samples = try c.decode(Int.self, forKey: .samples); frameCap = try c.decode(Int.self, forKey: .frameCap)
        compute = try c.decode(ComputePreference.self, forKey: .compute); showEffects = try c.decodeIfPresent(Bool.self, forKey: .showEffects) ?? true
        showParticles = try c.decodeIfPresent(Bool.self, forKey: .showParticles) ?? true; showFlightDeck = try c.decodeIfPresent(Bool.self, forKey: .showFlightDeck) ?? true; showMachine = try c.decodeIfPresent(Bool.self, forKey: .showMachine) ?? false; cabinMotion = try c.decodeIfPresent(Bool.self, forKey: .cabinMotion) ?? true; showTrafficTransponders = try c.decodeIfPresent(Bool.self, forKey: .showTrafficTransponders) ?? true; showCanopyEffects = try c.decodeIfPresent(Bool.self, forKey: .showCanopyEffects) ?? true
        if let savedTier = try c.decodeIfPresent(QualityTierChoice.self, forKey: .qualityTier) {
            qualityTier = savedTier
        } else {
            // Migrate 1.15.0 settings: default values adopt Automatic; non-default choices become Custom.
            let matchesLegacyDefaults = abs(resolutionScale - 1.0) < 1e-6 && atmosphere == .balanced && samples == 4 && frameCap == 60
            qualityTier = matchesLegacyDefaults ? .automatic : .custom
        }
        frameCapMode = try c.decodeIfPresent(FrameCapMode.self, forKey: .frameCapMode) ?? FrameCapMode.fromLegacyCap(frameCap)
    }

    public func resolvedTier(for hardware: HardwareProfile) -> QualityTier {
        switch qualityTier {
        case .automatic: return hardware.defaultTier
        case .essential: return .essential
        case .balanced: return .balanced
        case .high: return .high
        case .classic: return .classic
        case .custom: return hardware.defaultTier
        }
    }

    public func effectiveProfile(for hardware: HardwareProfile, highRefresh: Bool = false) -> RenderQualityProfile {
        if qualityTier == .custom {
            var p = RenderQualityProfile.forTier(hardware.defaultTier, highRefresh: highRefresh)
            p.internalScale = resolutionScale
            p.atmosphereSteps = atmosphere.steps
            p.samples = samples
            p.name = "Custom"
            return p
        }
        return RenderQualityProfile.forTier(resolvedTier(for: hardware), highRefresh: highRefresh)
    }

    public func options(showOrbits: Bool, showTrajectory: Bool, showMarkers: Bool, profile: RenderQualityProfile? = nil) -> RenderOptions {
        var o = RenderOptions()
        if let profile {
            o.atmosphereSteps = profile.atmosphereSteps
            o.samples = profile.samples
            o.allowSceneDetailReduction = profile.allowSceneDetailReduction
            o.qualityTier = profile.tier
        } else {
            o.atmosphereSteps = atmosphere.steps
            o.samples = samples
        }
        o.bloom = bloom; o.showEffects = showEffects; o.showParticles = showParticles; o.showFlightDeck = showFlightDeck
        o.showOrbits = showOrbits; o.showTrajectory = showTrajectory; o.showMarkers = showMarkers; o.showTrafficTransponders = showTrafficTransponders; o.showCanopyEffects = showCanopyEffects
        return o
    }
}

public struct AppSettings: Codable, Hashable {
    public var appearance = AppearanceChoice.system
    public var audio = AudioSettings()
    public var controls = ControlSettings()
    public var graphics = GraphicsSettings()
    public var showOrbits = true
    public var showTrajectory = true
    public var showMarkers = true
    /// Set once a flight from the 2.0.0 test version has been moved to Free Flight.
    public var hasMovedToFreeFlight = false
    /// Science overlays in Free Flight and in the showcase, and whether the showcase starts again at its end.
    public var science = ScienceOverlays()
    public var loopsTour = true
    /// Constellations, grids and names on the sky.
    public var sky = SkyOverlays()
    /// The small forces on the crew's own flight: the bulge of the planets is on from the start, sunlight is a choice.
    public var forces = Perturbations.standard
    /// Pages on the port, middle and starboard screens of the flight deck.
    public var cockpitPages = CockpitPage.standard
    public init() {}

    private enum CodingKeys: String, CodingKey { case appearance, audio, controls, graphics, showOrbits, showTrajectory, showMarkers, hasMovedToFreeFlight, science, loopsTour, forces, sky, cockpitPages }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try c.decode(AppearanceChoice.self, forKey: .appearance); audio = try c.decode(AudioSettings.self, forKey: .audio)
        controls = try c.decode(ControlSettings.self, forKey: .controls); graphics = try c.decode(GraphicsSettings.self, forKey: .graphics)
        showOrbits = try c.decode(Bool.self, forKey: .showOrbits); showTrajectory = try c.decode(Bool.self, forKey: .showTrajectory); showMarkers = try c.decode(Bool.self, forKey: .showMarkers)
        hasMovedToFreeFlight = try c.decodeIfPresent(Bool.self, forKey: .hasMovedToFreeFlight) ?? false
        science = try c.decodeIfPresent(ScienceOverlays.self, forKey: .science) ?? ScienceOverlays(); loopsTour = try c.decodeIfPresent(Bool.self, forKey: .loopsTour) ?? true
        sky = try c.decodeIfPresent(SkyOverlays.self, forKey: .sky) ?? SkyOverlays()
        let f = try c.decodeIfPresent(Perturbations.self, forKey: .forces) ?? .standard; forces = f.isValid ? f : .standard
        let p = (try? c.decodeIfPresent([CockpitPage].self, forKey: .cockpitPages)) ?? CockpitPage.standard; cockpitPages = p.count == 3 && Set(p).count == 3 ? p : CockpitPage.standard
    }

    private static let key = "heliora.settings.v1"
    static func load(_ defaults: UserDefaults = .standard) -> AppSettings {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
    }
    func save(_ defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: AppSettings.key) }
    }
}
