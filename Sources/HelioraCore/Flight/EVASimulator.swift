import Foundation
import simd

/// 6-DOF pilot inputs for the Zero-G EVA jetpack.
public struct EVAInput: Hashable, Codable, Sendable {
    /// Linear translation commands in [-1, 1] along suit forward (+x), right (+y), up (+z).
    public var surge: Double = 0
    public var sway: Double = 0
    public var heave: Double = 0
    /// Attitude rotation commands in [-1, 1].
    public var pitch: Double = 0
    public var yaw: Double = 0
    public var roll: Double = 0
    public var killRot: Bool = true

    public init(
        surge: Double = 0,
        sway: Double = 0,
        heave: Double = 0,
        pitch: Double = 0,
        yaw: Double = 0,
        roll: Double = 0,
        killRot: Bool = true
    ) {
        self.surge = surge
        self.sway = sway
        self.heave = heave
        self.pitch = pitch
        self.yaw = yaw
        self.roll = roll
        self.killRot = killRot
    }
}

public enum EVACameraMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case thirdPerson
    case visor

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .thirdPerson: "EVA Chase"
        case .visor: "Visor Cam"
        }
    }
}

/// Station-anchored safety tether for Zero-G EVA.
public struct EVATetherAnchor: Hashable, Codable, Sendable {
    public var station: StationID
    public var label: String
    /// Anchor coordinates in station-local axes, in metres.
    public var localPositionMeters: SIMD3<Double>
    public var maxLengthMeters: Double

    public init(
        station: StationID = .meridianDock,
        label: String = "Truss Airlock A",
        localPositionMeters: SIMD3<Double> = SIMD3(10.0, 2.8, 3.2),
        maxLengthMeters: Double = 85.0
    ) {
        self.station = station
        self.label = label
        self.localPositionMeters = localPositionMeters
        self.maxLengthMeters = maxLengthMeters
    }
}

/// Full 6-DOF Zero-G EVA suit state in the active station's local frame (metres).
public struct EVASuitState: Equatable, Sendable {
    public var isActive: Bool = false
    public var station: StationID = .meridianDock
    /// Suit centre-of-mass in station-local axes (+x fwd, +y port, +z zenith), in metres.
    public var positionMeters: SIMD3<Double> = SIMD3(22.0, 6.5, 4.8)
    public var velocityMPS: SIMD3<Double> = .zero
    public var attitude: simd_quatd = simd_quatd(angle: 0, axis: SIMD3(0, 0, 1))
    public var angularVelocityRad: SIMD3<Double> = .zero
    public var propellantKg: Double = 12.0
    public let maxPropellantKg: Double = 12.0
    public let specificImpulseSec: Double = 75.0
    public let suitDryMassKg: Double = 135.0
    public var tether: EVATetherAnchor = EVATetherAnchor()
    public var tetherAttached: Bool = true
    public var tetherTensionN: Double = 0.0
    public var o2Percent: Double = 96.4
    public var batteryPercent: Double = 92.8
    public var suitTempK: Double = 294.2
    public var magneticBootsEngaged: Bool = false
    public var cameraMode: EVACameraMode = .thirdPerson
    /// Instantaneous cold-gas thruster puff vector in suit-local axes (for Metal rendering).
    public var rcsBurst: SIMD3<Double> = .zero

    public init() {}

    public var distanceToAnchorMeters: Double {
        simd_length(positionMeters - tether.localPositionMeters)
    }

    public var tetherSlackMeters: Double {
        max(0, tether.maxLengthMeters - distanceToAnchorMeters)
    }

    public var isTetherTaut: Bool {
        tetherAttached && distanceToAnchorMeters >= tether.maxLengthMeters - 0.15
    }

    public var speedMPS: Double { simd_length(velocityMPS) }

    /// Remaining jetpack Δv from Tsiolkovsky rocket equation (m/s).
    public var remainingDeltaVMPS: Double {
        let total = suitDryMassKg + max(0, propellantKg)
        guard propellantKg > 1e-6 else { return 0 }
        return specificImpulseSec * 9.80665 * log(total / suitDryMassKg)
    }

    public static func deployed(at station: StationID) -> EVASuitState {
        var s = EVASuitState()
        s.isActive = true
        s.station = station
        s.tether = EVATetherAnchor(station: station, label: "Truss Airlock A", localPositionMeters: SIMD3(10.0, 2.8, 3.2), maxLengthMeters: 85.0)
        // Frame astronaut off the forward truss / docking collar, facing toward the station spine
        s.positionMeters = SIMD3(20.5, 6.2, 4.6)
        s.velocityMPS = SIMD3(-0.18, -0.06, 0.04)
        s.attitude = simd_quatd.looking(along: SIMD3(-0.88, -0.42, -0.22), up: SIMD3(0, 0, 1))
        s.rcsBurst = SIMD3(0.65, 0.25, 0.18)
        s.tetherAttached = true
        s.tetherTensionN = 0.0
        return s
    }
}

/// Deterministic 6-DOF Zero-G EVA jetpack & elastic-damped tether physics stepper.
public enum EVAPhysics {
    /// Maximum jetpack thrust per axis in Newtons (cold-gas N2 MMU / SAFER class).
    public static let maxThrustN = 48.0
    /// Maximum attitude torque in N·m.
    public static let maxTorqueNm = 14.0
    /// Effective moment of inertia (kg·m²).
    public static let inertiaKgM2 = 28.0
    /// Tether spring stiffness (N/m) and damping (N·s/m) beyond maxLengthMeters.
    public static let tetherStiffness = 220.0
    public static let tetherDamping = 42.0

    public static func step(_ state: inout EVASuitState, input: EVAInput, dt: Double) {
        guard state.isActive, dt > 0 else { return }
        let clampedDt = min(dt, 0.25)

        if state.magneticBootsEngaged {
            state.velocityMPS = .zero
            state.angularVelocityRad = .zero
            state.rcsBurst = .zero
            state.tetherTensionN = 0
            return
        }

        let mass = state.suitDryMassKg + max(0, state.propellantKg)
        let cmdLin = SIMD3(
            input.surge.clamped(-1, 1),
            input.sway.clamped(-1, 1),
            input.heave.clamped(-1, 1)
        )
        let cmdRot = SIMD3(
            input.roll.clamped(-1, 1),
            input.pitch.clamped(-1, 1),
            input.yaw.clamped(-1, 1)
        )

        var localThrust = SIMD3<Double>.zero
        var torque = SIMD3<Double>.zero
        var propBurn = 0.0
        let exhaustVel = state.specificImpulseSec * 9.80665

        if state.propellantKg > 1e-6 {
            let linMag = simd_length(cmdLin)
            if linMag > 1e-4 {
                let norm = linMag > 1 ? cmdLin / linMag : cmdLin
                localThrust = norm * maxThrustN
                propBurn += (simd_length(localThrust) / exhaustVel) * clampedDt
            }
            let rotMag = simd_length(cmdRot)
            if rotMag > 1e-4 {
                torque = cmdRot * maxTorqueNm
                propBurn += (simd_length(torque) / (0.65 * exhaustVel)) * clampedDt
            } else if input.killRot, simd_length(state.angularVelocityRad) > 1e-4 {
                let damp = -state.angularVelocityRad * 18.0
                let dMag = simd_length(damp)
                torque = dMag > maxTorqueNm ? damp * (maxTorqueNm / dMag) : damp
                propBurn += (simd_length(torque) / (0.85 * exhaustVel)) * clampedDt * 0.25
            }
        }

        state.propellantKg = max(0, state.propellantKg - propBurn)
        if simd_length(cmdLin) > 1e-3 && state.propellantKg > 0 {
            state.rcsBurst = cmdLin
        } else {
            state.rcsBurst *= max(0, 1.0 - clampedDt * 4.5)
        }

        // Convert local thrust to station-frame acceleration
        let worldForce = state.attitude.act(localThrust)
        var totalForce = worldForce

        // Elastic-damped safety tether constraint
        if state.tetherAttached {
            let rel = state.positionMeters - state.tether.localPositionMeters
            let dist = simd_length(rel)
            if dist > state.tether.maxLengthMeters, dist > 1e-6 {
                let dir = rel / dist
                let stretch = dist - state.tether.maxLengthMeters
                let radialVel = simd_dot(state.velocityMPS, dir)
                let tension = max(0, tetherStiffness * stretch + tetherDamping * max(0, radialVel))
                totalForce -= dir * tension
                state.tetherTensionN = tension
            } else {
                state.tetherTensionN = 0
            }
        } else {
            state.tetherTensionN = 0
        }

        // Symplectic Euler integration
        state.velocityMPS += (totalForce / mass) * clampedDt
        state.positionMeters += state.velocityMPS * clampedDt

        // Attitude integration
        state.angularVelocityRad += (torque / inertiaKgM2) * clampedDt
        let wMag = simd_length(state.angularVelocityRad)
        if wMag > 1e-6 {
            let dq = simd_quatd(angle: wMag * clampedDt, axis: state.angularVelocityRad / wMag)
            state.attitude = (state.attitude * dq).normalized
        }

        // Gentle life-support consumption
        state.o2Percent = max(0, state.o2Percent - clampedDt * 0.0025)
        state.batteryPercent = max(0, state.batteryPercent - clampedDt * 0.0018)
    }
}
