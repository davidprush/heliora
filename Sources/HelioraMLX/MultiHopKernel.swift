import Foundation
import HelioraCore
import MLX

/// Vectorized MLX GPU solver for multi-hop interplanetary itinerary candidate grids.
/// Pure array mathematics — no model or weights of any kind.
public final class MLXMultiHopSolver: MultiHopSolver, @unchecked Sendable {
    public let name = "MLX GPU"
    public let usesGPU = true
    public init() {}

    public func solve(_ request: MultiHopRequest) throws -> MultiHopItinerary {
        let began = DispatchTime.now().uptimeNanoseconds
        let stops = request.preset.stops
        guard stops.count >= 2 else {
            return MultiHopItinerary(preset: request.preset, preference: request.preference, legs: [], totalDeltaV: 0, totalDays: 0, fuelFraction: 0, totalAssistSavings: 0, solver: name, usesGPU: true, milliseconds: 0, tradeoffs: [])
        }
        let muSol = Float(Catalog.body(.sol).mu)

        /// Evaluates all candidate durations for one leg simultaneously as MLX GPU arrays.
        func legArrays(origin a: BodyID, destination b: BodyID, isFlyby: Bool) throws -> (durs: [Float], depDV: [Float], capDV: [Float], savings: [Float]) {
            let r1 = MultiHopMath.heliocentricRadius(a), r2 = MultiHopMath.heliocentricRadius(b)
            let durs = MultiHopMath.candidateDurations(r1: r1, r2: r2, count: request.samplesPerLeg)
            let hDays = Float(max(MultiHopMath.hohmannDays(r1: r1, r2: r2), 1.0))
            let aH = Float(0.5 * (r1 + r2))
            let r1f = Float(r1), r2f = Float(r2)
            let v1Circ = sqrt(muSol / r1f), v2Circ = sqrt(muSol / r2f)
            let v1H = sqrt(muSol * (2 / r1f - 1 / aH)), v2H = sqrt(muSol * (2 / r2f - 1 / aH))
            let p1 = MultiHopMath.parkingMetrics(a), p2 = MultiHopMath.parkingMetrics(b)
            let flyBody = Catalog.body(b)
            return try MLXGate.run {
                let dArr = MLXArray(durs)
                let ratio = maximum(dArr / hDays, MLXArray(Float(0.30)))
                let fastTerm = maximum(MLXArray(Float(1.0)) / ratio - Float(0.92), MLXArray(Float(0.0)))
                let slowTerm = maximum(ratio - Float(1.0), MLXArray(Float(0.0)))
                let speedScale = Float(1.0) + Float(1.55) * pow(fastTerm, Float(1.35)) + Float(0.14) * slowTerm
                let vInf1 = abs(v1H - v1Circ) * speedScale
                let vInf2 = abs(v2Circ - v2H) * speedScale
                let depArr = sqrt(vInf1 * vInf1 + Float(p1.vEsc * p1.vEsc)) - Float(p1.vPark)
                let capArr: MLXArray
                let savArr: MLXArray
                if isFlyby {
                    let rp = Float(flyBody.radius * 1.45), fMu = Float(max(flyBody.mu, 1.0))
                    let turnSin = minimum(MLXArray(Float(0.88)), Float(1.0) / (Float(1.0) + rp * vInf2 * vInf2 / fMu))
                    savArr = maximum(MLXArray(Float(0.35)), vInf2 * turnSin * Float(0.92))
                    capArr = maximum(MLXArray(Float(0.12)), vInf2 * Float(0.08))
                } else {
                    capArr = sqrt(vInf2 * vInf2 + Float(p2.vEsc * p2.vEsc)) - Float(p2.vPark)
                    savArr = MLXArray.zeros([durs.count], dtype: .float32)
                }
                try checkedEval(depArr, capArr, savArr)
                return (durs, depArr.asArray(Float.self), capArr.asArray(Float.self), savArr.asArray(Float.self))
            }
        }

        // Compute GPU candidate grids once per leg, then select optimal legs for each preference.
        var grids: [(durs: [Float], depDV: [Float], capDV: [Float], savings: [Float])] = []
        for i in 0..<(stops.count - 1) {
            grids.append(try legArrays(origin: stops[i], destination: stops[i + 1], isFlyby: i < stops.count - 2))
        }

        func pick(for pref: MultiHopPreference) -> ([MultiHopLeg], Double, Double, Double) {
            var legs: [MultiHopLeg] = []
            var cursor = request.epoch
            var sumDV = 0.0, sumDays = 0.0, sumSav = 0.0
            for i in 0..<(stops.count - 1) {
                let g = grids[i], a = stops[i], b = stops[i + 1], isFlyby = i < stops.count - 2
                var bestIdx = 0, bestScore = Double.infinity
                for idx in 0..<g.durs.count {
                    let s = MultiHopMath.score(totalDV: Double(g.depDV[idx] + g.capDV[idx]), totalDays: Double(g.durs[idx]), preference: pref)
                    if s < bestScore { bestScore = s; bestIdx = idx }
                }
                let chosenDays = Double(g.durs[bestIdx])
                let arr = cursor + chosenDays * Astro.day
                let leg = MultiHopLeg(id: i, origin: a, destination: b, departure: cursor, arrival: arr, durationDays: chosenDays, departureDeltaV: Double(g.depDV[bestIdx]), captureDeltaV: Double(g.capDV[bestIdx]), assistSavings: Double(g.savings[bestIdx]), flybyAltitudeKm: isFlyby ? Catalog.body(b).radius * 0.45 : nil)
                legs.append(leg)
                cursor = arr + (isFlyby ? 1.5 * Astro.day : 0)
                sumDV += leg.totalDeltaV; sumDays += chosenDays; sumSav += leg.assistSavings
            }
            return (legs, sumDV, sumDays, sumSav)
        }

        let chosen = pick(for: request.preference)
        let tradeoffs = MultiHopPreference.allCases.map { pref -> MultiHopSummary in
            let r = pick(for: pref)
            return MultiHopSummary(preference: pref, totalDeltaV: r.1, totalDays: r.2, fuelFraction: MultiHopMath.fuelFraction(totalDeltaV: r.1, capacity: request.shipDeltaVCapacity))
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        return MultiHopItinerary(preset: request.preset, preference: request.preference, legs: chosen.0, totalDeltaV: chosen.1, totalDays: chosen.2, fuelFraction: MultiHopMath.fuelFraction(totalDeltaV: chosen.1, capacity: request.shipDeltaVCapacity), totalAssistSavings: chosen.3, solver: name, usesGPU: true, milliseconds: ms, tradeoffs: tradeoffs)
    }
}
