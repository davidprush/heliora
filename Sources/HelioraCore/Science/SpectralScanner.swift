import Foundation
import simd

/// Five-component planetary & small-body surface/coma composition breakdown (normalized shares summing to 1.0).
public struct SpectralComposition: Codable, Hashable, Sendable {
    public var waterIce: Float
    public var methane: Float
    public var silicates: Float
    public var ironNickel: Float
    public var organics: Float

    public init(waterIce: Float, methane: Float, silicates: Float, ironNickel: Float, organics: Float) {
        let sum = max(waterIce + methane + silicates + ironNickel + organics, 1e-6)
        self.waterIce = waterIce / sum
        self.methane = methane / sum
        self.silicates = silicates / sum
        self.ironNickel = ironNickel / sum
        self.organics = organics / sum
    }

    public var entries: [(name: String, formula: String, share: Float)] {
        [
            ("Water Ice", "H₂O", waterIce),
            ("Methane", "CH₄", methane),
            ("Silicates", "SiO₂", silicates),
            ("Iron–Nickel", "Fe–Ni", ironNickel),
            ("Organics", "CHON", organics)
        ]
    }
}

/// A discoverable spectral or surface science anomaly detected by the scanner.
public struct SpectralAnomaly: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var body: BodyID
    public var title: String
    public var detail: String
    public var wavelengthMicrons: Float
    public var confidence: Float

    public init(id: String, body: BodyID, title: String, detail: String, wavelengthMicrons: Float, confidence: Float) {
        self.id = id; self.body = body; self.title = title; self.detail = detail
        self.wavelengthMicrons = wavelengthMicrons; self.confidence = confidence
    }
}

/// Complete 64-band live reflectance/absorption spectrum reading (0.40 – 4.20 µm).
public struct SpectralReading: Hashable, Sendable {
    public static let bandCount = 64
    public static let minMicrons: Float = 0.40
    public static let maxMicrons: Float = 4.20

    public var body: BodyID
    public var wavelengths: [Float]
    /// Normalized reflectance (0...1) across all 64 bands, including characteristic absorption dips.
    public var reflectance: [Float]
    public var composition: SpectralComposition
    public var anomaly: SpectralAnomaly?
    public var signalToNoise: Float
    public var milliseconds: Double
    public var solver: String
    public var usesGPU: Bool

    public init(body: BodyID, wavelengths: [Float], reflectance: [Float], composition: SpectralComposition, anomaly: SpectralAnomaly?, signalToNoise: Float, milliseconds: Double, solver: String, usesGPU: Bool) {
        self.body = body; self.wavelengths = wavelengths; self.reflectance = reflectance
        self.composition = composition; self.anomaly = anomaly; self.signalToNoise = signalToNoise
        self.milliseconds = milliseconds; self.solver = solver; self.usesGPU = usesGPU
    }

    public static let standardWavelengths: [Float] = (0..<bandCount).map { i in
        minMicrons + (maxMicrons - minMicrons) * Float(i) / Float(bandCount - 1)
    }
}

/// Reference spectral profile for a Solar System body.
public struct BodySpectralProfile: Sendable {
    public var composition: SpectralComposition
    /// Continuum slope across 0.4–4.2 µm.
    public var continuumSlope: Float
    public var baseAlbedo: Float
    public var anomalyTitle: String
    public var anomalyDetail: String
    public var anomalyBandMicrons: Float

    /// Endmember absorption centers (µm) and widths (µm) shared by CPU and MLX GPU analyzers.
    public static let absorptionCenters: [Float] = [1.50, 2.02, 2.31, 0.96, 3.42]
    public static let absorptionWidths: [Float]  = [0.16, 0.20, 0.14, 0.26, 0.18]
    public static let absorptionDepths: [Float]  = [0.62, 0.56, 0.52, 0.36, 0.48]

    public static func of(_ id: BodyID) -> BodySpectralProfile {
        switch id {
        case .halley, .encke, .churyumov:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.46, methane: 0.14, silicates: 0.15, ironNickel: 0.04, organics: 0.21),
                continuumSlope: 0.12, baseAlbedo: 0.72,
                anomalyTitle: "Active Cyanogen & CO⁺ Jet",
                anomalyDetail: "Strong 1.50 µm H₂O sublimation band paired with 3.42 µm complex organic emission.",
                anomalyBandMicrons: 3.42
            )
        case .enceladus:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.74, methane: 0.07, silicates: 0.05, ironNickel: 0.02, organics: 0.12),
                continuumSlope: -0.06, baseAlbedo: 0.94,
                anomalyTitle: "Hydrothermal Cryo-Plume Salts",
                anomalyDetail: "Crystalline H₂O ice at 1.50 & 2.02 µm with nanosilica and macromolecular organics from Tiger Stripes.",
                anomalyBandMicrons: 1.50
            )
        case .io:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.02, methane: 0.03, silicates: 0.62, ironNickel: 0.28, organics: 0.05),
                continuumSlope: 0.18, baseAlbedo: 0.64,
                anomalyTitle: "SO₂ Frost & High-T Silicate Vent",
                anomalyDetail: "Thermal excess past 3.2 µm from Pele/Tvashtar magma curtains with deep 0.96 µm pyroxene trough.",
                anomalyBandMicrons: 0.96
            )
        case .titan:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.24, methane: 0.36, silicates: 0.04, ironNickel: 0.01, organics: 0.35),
                continuumSlope: 0.16, baseAlbedo: 0.56,
                anomalyTitle: "Kraken Mare Tholin & CH₄ Shore",
                anomalyDetail: "Deep 2.31 µm liquid methane window and rich 3.42 µm tholin hydrocarbon shoreline signature.",
                anomalyBandMicrons: 2.31
            )
        case .mars:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.08, methane: 0.02, silicates: 0.58, ironNickel: 0.26, organics: 0.06),
                continuumSlope: 0.14, baseAlbedo: 0.54,
                anomalyTitle: "Jezero Hydrated Clay & Hematite",
                anomalyDetail: "Ferrous silicate trough near 0.96 µm with weak 2.02 µm bound-water phyllosilicate signature.",
                anomalyBandMicrons: 0.96
            )
        case .moon:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.03, methane: 0.01, silicates: 0.66, ironNickel: 0.29, organics: 0.01),
                continuumSlope: 0.10, baseAlbedo: 0.44,
                anomalyTitle: "Mare Basalt Ilmenite Vein",
                anomalyDetail: "High-Ti basaltic regolith with pronounced 0.96 µm olivine/pyroxene band and Fe-Ni micro-breccia.",
                anomalyBandMicrons: 0.96
            )
        case .ceres, .vesta:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.22, methane: 0.03, silicates: 0.44, ironNickel: 0.24, organics: 0.07),
                continuumSlope: 0.06, baseAlbedo: 0.52,
                anomalyTitle: "Carbonate & Metallic Regolith Pocket",
                anomalyDetail: "Hydrated clay/carbonate band paired with high-albedo Fe–Ni belt impact ejecta.",
                anomalyBandMicrons: 2.02
            )
        case .earth:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.42, methane: 0.05, silicates: 0.28, ironNickel: 0.07, organics: 0.18),
                continuumSlope: -0.04, baseAlbedo: 0.78,
                anomalyTitle: "Biosphere Chlorophyll & H₂O Vapor",
                anomalyDetail: "Sharp 0.72 µm vegetation red-edge paired with deep atmospheric water & methane bands.",
                anomalyBandMicrons: 1.50
            )
        case .saturn, .jupiter, .uranus, .neptune:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.34, methane: 0.44, silicates: 0.04, ironNickel: 0.02, organics: 0.16),
                continuumSlope: -0.02, baseAlbedo: 0.76,
                anomalyTitle: "Upper-Troposphere CH₄–NH₃ Band",
                anomalyDetail: "Strong 2.31 µm methane absorption across upper cloud decks and ring-ice scatter.",
                anomalyBandMicrons: 2.31
            )
        default:
            return BodySpectralProfile(
                composition: SpectralComposition(waterIce: 0.30, methane: 0.10, silicates: 0.34, ironNickel: 0.18, organics: 0.08),
                continuumSlope: 0.05, baseAlbedo: 0.60,
                anomalyTitle: "Surface Mineral Contrast",
                anomalyDetail: "Multi-band reflectance variation detected along current orbital ground track.",
                anomalyBandMicrons: 1.50
            )
        }
    }
}

/// Computes live 64-band reflectance/absorption spectra and anomaly confidence on CPU or MLX GPU.
public protocol SpectralAnalyzer: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    func analyze(body: BodyID, phaseAngle: Double, distanceKm: Double, clock: Double) throws -> SpectralReading
}

/// Deterministic pure-Swift reference spectral analyzer.
public final class CPUSpectralAnalyzer: SpectralAnalyzer {
    public let name = "Swift CPU (deterministic)"
    public let usesGPU = false
    public init() {}

    public func analyze(body: BodyID, phaseAngle: Double, distanceKm: Double, clock: Double) -> SpectralReading {
        let began = DispatchTime.now().uptimeNanoseconds
        let profile = BodySpectralProfile.of(body)
        let wavelengths = SpectralReading.standardWavelengths
        let weights: [Float] = [
            profile.composition.waterIce,
            profile.composition.waterIce * 0.85,
            profile.composition.methane,
            profile.composition.silicates * 0.75 + profile.composition.ironNickel * 0.45,
            profile.composition.organics
        ]
        let centers = BodySpectralProfile.absorptionCenters
        let widths = BodySpectralProfile.absorptionWidths
        let depths = BodySpectralProfile.absorptionDepths
        let phaseBoost = Float(0.88 + 0.12 * cos(phaseAngle * 0.5))
        let modulation = Float(0.015 * sin(clock * 0.35))

        var reflectance = [Float](repeating: 0, count: wavelengths.count)
        for i in wavelengths.indices {
            let lam = wavelengths[i]
            let u = (lam - SpectralReading.minMicrons) / (SpectralReading.maxMicrons - SpectralReading.minMicrons)
            var continuum = (profile.baseAlbedo + profile.continuumSlope * (u - 0.5)) * phaseBoost
            continuum += modulation * sin(lam * 3.1 + Float(clock * 0.2))
            var absorption: Float = 0
            for k in 0..<5 {
                let d = (lam - centers[k]) / widths[k]
                absorption += weights[k] * depths[k] * exp(-0.5 * d * d)
            }
            let r = continuum * max(0.08, 1.0 - absorption)
            reflectance[i] = min(max(r, 0.02), 1.0)
        }

        let proximity = Float(1.0 / (1.0 + max(distanceKm, 1.0) / 85_000.0))
        let snr = min(max(24.0 + 72.0 * proximity, 18.0), 99.0)
        let confidence = min(max(0.76 + 0.22 * proximity, 0.70), 0.99)
        let anomaly = SpectralAnomaly(
            id: "\(body.rawValue)-anomaly",
            body: body,
            title: profile.anomalyTitle,
            detail: profile.anomalyDetail,
            wavelengthMicrons: profile.anomalyBandMicrons,
            confidence: confidence
        )
        let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        return SpectralReading(
            body: body,
            wavelengths: wavelengths,
            reflectance: reflectance,
            composition: profile.composition,
            anomaly: anomaly,
            signalToNoise: snr,
            milliseconds: ms,
            solver: name,
            usesGPU: false
        )
    }
}
