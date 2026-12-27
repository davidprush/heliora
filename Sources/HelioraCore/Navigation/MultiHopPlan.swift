import Foundation
import simd

/// Curated multi-leg interplanetary itineraries for the MLX mission planner.
public enum MultiHopPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case grandOuterTour
    case venusJupiterSlingshot
    case beltExpedition
    case titanExpress

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .grandOuterTour: "Earth → Mars → Jupiter → Saturn"
        case .venusJupiterSlingshot: "Earth → Venus → Jupiter"
        case .beltExpedition: "Earth → Mars → Ceres"
        case .titanExpress: "Earth → Jupiter → Saturn"
        }
    }
    public var shortTitle: String {
        switch self {
        case .grandOuterTour: "Grand Outer Tour"
        case .venusJupiterSlingshot: "Venus–Jupiter Slingshot"
        case .beltExpedition: "Belt Expedition"
        case .titanExpress: "Titan Express"
        }
    }
    public var stops: [BodyID] {
        switch self {
        case .grandOuterTour: [.earth, .mars, .jupiter, .saturn]
        case .venusJupiterSlingshot: [.earth, .venus, .jupiter]
        case .beltExpedition: [.earth, .mars, .ceres]
        case .titanExpress: [.earth, .jupiter, .saturn]
        }
    }
}

public enum MultiHopPreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case balanced, minDeltaV, fastest
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .balanced: "Balanced"
        case .minDeltaV: "Min Δv"
        case .fastest: "Fastest"
        }
    }
}

public struct MultiHopLeg: Hashable, Sendable, Identifiable {
    public let id: Int
    public let origin: BodyID
    public let destination: BodyID
    public let departure: SimulationTime
    public let arrival: SimulationTime
    public let durationDays: Double
    /// Departure injection burn in km/s.
    public let departureDeltaV: Double
    /// Arrival capture / braking burn in km/s (0 on a pure gravity-assist flyby).
    public let captureDeltaV: Double
    /// Estimated Δv saved by gravity-assist bending at the intermediate body, in km/s.
    public let assistSavings: Double
    /// Periapsis altitude above the intermediate flyby body in km, if this leg ends in an assist.
    public let flybyAltitudeKm: Double?
    public var totalDeltaV: Double { departureDeltaV + captureDeltaV }
    public init(id: Int, origin: BodyID, destination: BodyID, departure: SimulationTime, arrival: SimulationTime, durationDays: Double, departureDeltaV: Double, captureDeltaV: Double, assistSavings: Double, flybyAltitudeKm: Double?) {
        self.id = id; self.origin = origin; self.destination = destination; self.departure = departure; self.arrival = arrival; self.durationDays = durationDays; self.departureDeltaV = departureDeltaV; self.captureDeltaV = captureDeltaV; self.assistSavings = assistSavings; self.flybyAltitudeKm = flybyAltitudeKm
    }
}

public struct MultiHopSummary: Hashable, Sendable {
    public let preference: MultiHopPreference
    public let totalDeltaV: Double
    public let totalDays: Double
    public let fuelFraction: Double
    public init(preference: MultiHopPreference, totalDeltaV: Double, totalDays: Double, fuelFraction: Double) {
        self.preference = preference; self.totalDeltaV = totalDeltaV; self.totalDays = totalDays; self.fuelFraction = fuelFraction
    }
}

public struct MultiHopItinerary: Hashable, Sendable {
    public let preset: MultiHopPreset
    public let preference: MultiHopPreference
    public let legs: [MultiHopLeg]
    public let totalDeltaV: Double
    public let totalDays: Double
    /// Share of ISV Meridian propellant capacity needed (0...1+).
    public let fuelFraction: Double
    public let totalAssistSavings: Double
    public let solver: String
    public let usesGPU: Bool
    public let milliseconds: Double
    public let tradeoffs: [MultiHopSummary]
    public init(preset: MultiHopPreset, preference: MultiHopPreference, legs: [MultiHopLeg], totalDeltaV: Double, totalDays: Double, fuelFraction: Double, totalAssistSavings: Double, solver: String, usesGPU: Bool, milliseconds: Double, tradeoffs: [MultiHopSummary]) {
        self.preset = preset; self.preference = preference; self.legs = legs; self.totalDeltaV = totalDeltaV; self.totalDays = totalDays; self.fuelFraction = fuelFraction; self.totalAssistSavings = totalAssistSavings; self.solver = solver; self.usesGPU = usesGPU; self.milliseconds = milliseconds; self.tradeoffs = tradeoffs
    }
}

/// Request parameters for evaluating a candidate grid of multi-hop leg timings.
public struct MultiHopRequest: Sendable {
    public let preset: MultiHopPreset
    public let epoch: SimulationTime
    public let preference: MultiHopPreference
    public let samplesPerLeg: Int
    public let shipDeltaVCapacity: Double

    public init(preset: MultiHopPreset, epoch: SimulationTime, preference: MultiHopPreference = .balanced, samplesPerLeg: Int = 64, shipDeltaVCapacity: Double = 65.0) {
        self.preset = preset; self.epoch = epoch; self.preference = preference
        self.samplesPerLeg = max(16, samplesPerLeg); self.shipDeltaVCapacity = max(1, shipDeltaVCapacity)
    }
}

/// Batched multi-hop itinerary solver protocol implemented on both CPU (deterministic) and MLX GPU.
public protocol MultiHopSolver: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    func solve(_ request: MultiHopRequest) throws -> MultiHopItinerary
}

/// Shared orbital geometry helper used by both CPU and MLX GPU multi-hop solvers so results agree cleanly.
public enum MultiHopMath {
    /// Semi-major axis around the Sun in km for heliocentric bodies (or their parent planet for moons).
    public static func heliocentricRadius(_ id: BodyID) -> Double {
        let b = Catalog.body(id)
        if b.parent == .sol { return max(b.semiMajorAxis, 1e6) }
        if let p = b.parent { return max(Catalog.body(p).semiMajorAxis, 1e6) }
        return Astro.au
    }

    /// Parking orbit speed and escape velocity factor at a body, in km/s.
    public static func parkingMetrics(_ id: BodyID) -> (vPark: Double, vEsc: Double) {
        let b = Catalog.body(id)
        let r = b.radius + max(250, b.radius * 0.08)
        let vPark = sqrt(b.mu / r)
        return (vPark, vPark * sqrt(2))
    }

    /// Nominal Hohmann transfer duration in days between two heliocentric radii.
    public static func hohmannDays(r1: Double, r2: Double) -> Double {
        let a = 0.5 * (r1 + r2)
        return .pi * sqrt(a * a * a / Catalog.body(.sol).mu) / Astro.day
    }

    /// Candidate transfer durations (in days) for one leg, spanning fast torch/hyperbolic to minimum-energy Hohmann.
    public static func candidateDurations(r1: Double, r2: Double, count: Int) -> [Float] {
        let h = hohmannDays(r1: r1, r2: r2)
        let lo = max(18.0, h * 0.38), hi = h * 1.18
        return (0..<count).map { i in
            Float(lo + (hi - lo) * Double(i) / Double(max(count - 1, 1)))
        }
    }

    /// Deterministic single-leg Δv and assist-savings formula evaluated identically on CPU and MLX GPU.
    public static func legMetrics(r1: Double, r2: Double, durationDays: Double, isFlyby: Bool, flybyMu: Double, flybyRadius: Double, originPark: (Double, Double), destPark: (Double, Double)) -> (depDV: Double, capDV: Double, savings: Double) {
        let muSol = Catalog.body(.sol).mu
        let hDays = hohmannDays(r1: r1, r2: r2)
        let ratio = max(0.30, durationDays / max(hDays, 1.0))
        let aH = 0.5 * (r1 + r2)
        let v1Circ = sqrt(muSol / r1), v2Circ = sqrt(muSol / r2)
        let v1H = sqrt(muSol * (2 / r1 - 1 / aH)), v2H = sqrt(muSol * (2 / r2 - 1 / aH))
        // Faster-than-Hohmann transfers raise excess velocity smoothly.
        let speedScale = 1.0 + 1.55 * pow(max(0.0, 1.0 / ratio - 0.92), 1.35) + 0.14 * max(0.0, ratio - 1.0)
        let vInf1 = abs(v1H - v1Circ) * speedScale
        let vInf2 = abs(v2Circ - v2H) * speedScale
        let depDV = sqrt(vInf1 * vInf1 + originPark.1 * originPark.1) - originPark.0
        let rawCap = sqrt(vInf2 * vInf2 + destPark.1 * destPark.1) - destPark.0
        if isFlyby {
            // Powered gravity assist: Oberth bending recovers a substantial share of turn Δv.
            let rp = flybyRadius * 1.45
            let turnSin = min(0.88, 1.0 / (1.0 + rp * vInf2 * vInf2 / max(flybyMu, 1.0)))
            let savings = max(0.35, vInf2 * turnSin * 0.92)
            let trimBurn = max(0.12, 0.08 * vInf2)
            return (depDV, trimBurn, savings)
        } else {
            return (depDV, rawCap, 0.0)
        }
    }

    public static func score(totalDV: Double, totalDays: Double, preference: MultiHopPreference) -> Double {
        switch preference {
        case .minDeltaV: return totalDV + 0.0005 * totalDays
        case .fastest: return totalDays * 0.045 + totalDV * 0.35
        case .balanced: return totalDV + 0.0065 * totalDays
        }
    }

    public static func fuelFraction(totalDeltaV: Double, capacity: Double) -> Double {
        // Tsiolkovsky propellant fraction scaled cleanly to ISV Meridian's D-He3 stage.
        let ve = 180.0 // km/s effective exhaust velocity for D-He3 fusion torch
        let ratio = 1.0 - exp(-max(0, totalDeltaV) / ve)
        let capRatio = max(0.01, 1.0 - exp(-capacity / ve))
        return min(1.5, ratio / capRatio)
    }
}

/// Deterministic CPU reference solver for multi-hop interplanetary itineraries.
public final class CPUMultiHopSolver: MultiHopSolver {
    public let name = "Swift CPU (deterministic)"
    public let usesGPU = false
    public init() {}

    public func solve(_ request: MultiHopRequest) throws -> MultiHopItinerary {
        let began = DispatchTime.now().uptimeNanoseconds
        let stops = request.preset.stops
        guard stops.count >= 2 else {
            return MultiHopItinerary(preset: request.preset, preference: request.preference, legs: [], totalDeltaV: 0, totalDays: 0, fuelFraction: 0, totalAssistSavings: 0, solver: name, usesGPU: false, milliseconds: 0, tradeoffs: [])
        }
        func evaluate(for pref: MultiHopPreference) -> ([MultiHopLeg], Double, Double, Double) {
            var legs: [MultiHopLeg] = []
            var cursor = request.epoch
            var sumDV = 0.0, sumDays = 0.0, sumSav = 0.0
            for i in 0..<(stops.count - 1) {
                let a = stops[i], b = stops[i + 1], isFlyby = i < stops.count - 2
                let r1 = MultiHopMath.heliocentricRadius(a), r2 = MultiHopMath.heliocentricRadius(b)
                let durs = MultiHopMath.candidateDurations(r1: r1, r2: r2, count: request.samplesPerLeg)
                let p1 = MultiHopMath.parkingMetrics(a), p2 = MultiHopMath.parkingMetrics(b)
                let flyBody = Catalog.body(b)
                var bestIdx = 0, bestScore = Double.infinity
                var bestMetrics = (0.0, 0.0, 0.0)
                for (idx, d) in durs.enumerated() {
                    let m = MultiHopMath.legMetrics(r1: r1, r2: r2, durationDays: Double(d), isFlyby: isFlyby, flybyMu: flyBody.mu, flybyRadius: flyBody.radius, originPark: p1, destPark: p2)
                    let s = MultiHopMath.score(totalDV: m.depDV + m.capDV, totalDays: Double(d), preference: pref)
                    if s < bestScore { bestScore = s; bestIdx = idx; bestMetrics = m }
                }
                let chosenDays = Double(durs[bestIdx])
                let arr = cursor + chosenDays * Astro.day
                let leg = MultiHopLeg(id: i, origin: a, destination: b, departure: cursor, arrival: arr, durationDays: chosenDays, departureDeltaV: bestMetrics.0, captureDeltaV: bestMetrics.1, assistSavings: bestMetrics.2, flybyAltitudeKm: isFlyby ? flyBody.radius * 0.45 : nil)
                legs.append(leg)
                cursor = arr + (isFlyby ? 1.5 * Astro.day : 0)
                sumDV += leg.totalDeltaV; sumDays += chosenDays; sumSav += leg.assistSavings
            }
            return (legs, sumDV, sumDays, sumSav)
        }
        let chosen = evaluate(for: request.preference)
        let tradeoffs = MultiHopPreference.allCases.map { pref -> MultiHopSummary in
            let r = evaluate(for: pref)
            return MultiHopSummary(preference: pref, totalDeltaV: r.1, totalDays: r.2, fuelFraction: MultiHopMath.fuelFraction(totalDeltaV: r.1, capacity: request.shipDeltaVCapacity))
        }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        return MultiHopItinerary(preset: request.preset, preference: request.preference, legs: chosen.0, totalDeltaV: chosen.1, totalDays: chosen.2, fuelFraction: MultiHopMath.fuelFraction(totalDeltaV: chosen.1, capacity: request.shipDeltaVCapacity), totalAssistSavings: chosen.3, solver: name, usesGPU: false, milliseconds: ms, tradeoffs: tradeoffs)
    }
}

/// Stages of one-click Autopilot Burn Execution with instant manual override.
public enum AutopilotStage: String, Codable, Sendable {
    case idle, aligning, countdown, burning, coasting, insertion, complete, overridden
    public var title: String {
        switch self {
        case .idle: "Standby"
        case .aligning: "Attitude Slew"
        case .countdown: "Burn Countdown"
        case .burning: "Main Engine Burn"
        case .coasting: "Coast Warp"
        case .insertion: "Orbital Insertion"
        case .complete: "Orbit Achieved"
        case .overridden: "Manual Override"
        }
    }
    public var isActive: Bool {
        switch self {
        case .aligning, .countdown, .burning, .coasting, .insertion: true
        case .idle, .complete, .overridden: false
        }
    }
}

/// State machine for one-click autopilot burn execution on a planned transfer or multi-hop leg.
public struct AutopilotExecution: Hashable, Sendable {
    public var stage: AutopilotStage = .idle
    public var destination: BodyID?
    public var legIndex: Int = 0
    public var totalLegs: Int = 1
    public var stageElapsed: Double = 0
    public var countdownSeconds: Double = 3.0
    public var targetDeltaV: Double = 0
    public var remainingDeltaV: Double = 0

    public init() {}

    public mutating func start(destination: BodyID, deltaV: Double, legIndex: Int = 0, totalLegs: Int = 1) {
        self.destination = destination; self.legIndex = legIndex; self.totalLegs = max(1, totalLegs)
        self.targetDeltaV = max(0.05, deltaV); self.remainingDeltaV = self.targetDeltaV
        self.stage = .aligning; self.stageElapsed = 0; self.countdownSeconds = 3.0
    }

    public mutating func overrideManual() {
        guard stage.isActive else { return }
        stage = .overridden
        stageElapsed = 0
    }

    public mutating func reset() {
        self = AutopilotExecution()
    }

    /// Advances the autopilot state machine by real seconds and returns desired throttle (0...1) and warp factor.
    public mutating func step(realSeconds dt: Double, alignmentDegrees: Double) -> (throttle: Double, warp: Double) {
        guard stage.isActive, dt > 0 else { return (0, 1) }
        stageElapsed += dt
        switch stage {
        case .aligning:
            if alignmentDegrees <= 2.5 || stageElapsed >= 2.2 {
                stage = .countdown; stageElapsed = 0; countdownSeconds = 3.0
            }
            return (0, 1)
        case .countdown:
            countdownSeconds = max(0, 3.0 - stageElapsed)
            if countdownSeconds <= 0.01 {
                stage = .burning; stageElapsed = 0
            }
            return (0, 1)
        case .burning:
            let burnRate = max(0.35, targetDeltaV / 4.5)
            remainingDeltaV = max(0, remainingDeltaV - burnRate * dt)
            if remainingDeltaV <= 0.01 || stageElapsed >= 6.0 {
                stage = .coasting; stageElapsed = 0
                return (0, 1000)
            }
            return (1.0, 1)
        case .coasting:
            if stageElapsed >= 3.5 {
                stage = .insertion; stageElapsed = 0
                return (0.65, 1)
            }
            return (0, 1000)
        case .insertion:
            if stageElapsed >= 2.5 {
                stage = .complete; stageElapsed = 0
                return (0, 1)
            }
            return (0.65, 1)
        default:
            return (0, 1)
        }
    }
}
