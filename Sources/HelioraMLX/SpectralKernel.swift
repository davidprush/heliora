import Foundation
import HelioraCore
import MLX

/// MLX GPU tensor spectral synthesizer and anomaly analyzer.
/// Evaluates the exact same 64-band Gaussian absorption model as CPUSpectralAnalyzer using batched MLXArray ops.
public final class MLXSpectralAnalyzer: SpectralAnalyzer, @unchecked Sendable {
    public let name = "MLX GPU"
    public let usesGPU = true

    public init() {}

    public func analyze(body: BodyID, phaseAngle: Double, distanceKm: Double, clock: Double) throws -> SpectralReading {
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
        let phaseBoost = Float(0.88 + 0.12 * cos(phaseAngle * 0.5))
        let modulation = Float(0.015 * sin(clock * 0.35))

        let reflectance: [Float] = try MLXGate.run {
            let lam = MLXArray(wavelengths, [wavelengths.count, 1])
            let u = (lam - SpectralReading.minMicrons) / (SpectralReading.maxMicrons - SpectralReading.minMicrons)
            let continuum = (profile.baseAlbedo + profile.continuumSlope * (u - 0.5)) * phaseBoost
                + modulation * sin(lam * Float(3.1) + Float(clock * 0.2))

            let centers = MLXArray(BodySpectralProfile.absorptionCenters, [1, 5])
            let widths = MLXArray(BodySpectralProfile.absorptionWidths, [1, 5])
            let depths = MLXArray(BodySpectralProfile.absorptionDepths, [1, 5])
            let w = MLXArray(weights, [1, 5])

            let diff = (lam - centers) / widths
            let gauss = exp(Float(-0.5) * diff * diff)
            let absorption = sum(w * depths * gauss, axis: 1, keepDims: true)
            let transmit = maximum(MLXArray(Float(0.08)), Float(1.0) - absorption)
            let clipped = clip(continuum * transmit, min: Float(0.02), max: Float(1.0)).reshaped([wavelengths.count])
            try checkedEval(clipped)
            return clipped.asArray(Float.self)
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
            usesGPU: true
        )
    }
}
