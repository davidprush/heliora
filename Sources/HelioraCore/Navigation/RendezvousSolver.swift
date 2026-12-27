import Foundation
import simd

/// Input parameters for a two-burn orbital rendezvous maneuver (Hohmann + Clohessy-Wiltshire phasing).
public struct RendezvousRequest: Hashable, Codable, Sendable {
    public var body: BodyID
    public var station: StationID
    public var chaserAltitudeKm: Double
    public var targetAltitudeKm: Double
    public var phaseAngleDeg: Double
    public var shipPropellantDeltaVMPS: Double
    public var waypointCount: Int

    public init(
        body: BodyID = .earth,
        station: StationID = .meridianDock,
        chaserAltitudeKm: Double = 415.0,
        targetAltitudeKm: Double = 540.0,
        phaseAngleDeg: Double = 14.5,
        shipPropellantDeltaVMPS: Double = 2400.0,
        waypointCount: Int = 48
    ) {
        self.body = body
        self.station = station
        self.chaserAltitudeKm = chaserAltitudeKm
        self.targetAltitudeKm = targetAltitudeKm
        self.phaseAngleDeg = phaseAngleDeg
        self.shipPropellantDeltaVMPS = shipPropellantDeltaVMPS
        self.waypointCount = max(8, min(waypointCount, 128))
    }
}

/// One point along the relative LVLH rendezvous approach corridor.
public struct RendezvousWaypoint: Hashable, Codable, Sendable {
    public let fraction: Double
    public let timeSeconds: Double
    /// Radial offset from target orbit (+outward), in km.
    public let radialOffsetKm: Double
    /// Along-track offset behind/ahead of station (+prograde), in km.
    public let alongTrackOffsetKm: Double
    /// Cross-track offset (normal), in km.
    public let crossTrackOffsetKm: Double
    /// Relative closing speed in m/s.
    public let speedMPS: Double

    public init(
        fraction: Double,
        timeSeconds: Double,
        radialOffsetKm: Double,
        alongTrackOffsetKm: Double,
        crossTrackOffsetKm: Double,
        speedMPS: Double
    ) {
        self.fraction = fraction
        self.timeSeconds = timeSeconds
        self.radialOffsetKm = radialOffsetKm
        self.alongTrackOffsetKm = alongTrackOffsetKm
        self.crossTrackOffsetKm = crossTrackOffsetKm
        self.speedMPS = speedMPS
    }
}

/// Computed two-burn orbital rendezvous guidance solution.
public struct RendezvousSolution: Hashable, Codable, Sendable {
    public let request: RendezvousRequest
    public let transferTimeSeconds: Double
    public let phaseLeadDeg: Double
    public let burn1DeltaVMPS: Double
    public let burn2DeltaVMPS: Double
    public let totalDeltaVMPS: Double
    public let fuelMarginMPS: Double
    public let corridorStatus: String
    public let waypoints: [RendezvousWaypoint]
    public let backendName: String
    public let usesGPU: Bool
    public let solveTimeMs: Double

    public init(
        request: RendezvousRequest,
        transferTimeSeconds: Double,
        phaseLeadDeg: Double,
        burn1DeltaVMPS: Double,
        burn2DeltaVMPS: Double,
        totalDeltaVMPS: Double,
        fuelMarginMPS: Double,
        corridorStatus: String,
        waypoints: [RendezvousWaypoint],
        backendName: String,
        usesGPU: Bool,
        solveTimeMs: Double
    ) {
        self.request = request
        self.transferTimeSeconds = transferTimeSeconds
        self.phaseLeadDeg = phaseLeadDeg
        self.burn1DeltaVMPS = burn1DeltaVMPS
        self.burn2DeltaVMPS = burn2DeltaVMPS
        self.totalDeltaVMPS = totalDeltaVMPS
        self.fuelMarginMPS = fuelMarginMPS
        self.corridorStatus = corridorStatus
        self.waypoints = waypoints
        self.backendName = backendName
        self.usesGPU = usesGPU
        self.solveTimeMs = solveTimeMs
    }
}

/// Shared interface for CPU and MLX GPU orbital rendezvous solvers.
public protocol RendezvousSolver: Sendable {
    var backendName: String { get }
    var usesGPU: Bool { get }
    func solve(_ request: RendezvousRequest) -> RendezvousSolution
}

/// Analytical core shared between CPU and MLX GPU solvers so both compute identical orbital physics.
public enum RendezvousCore {
    public struct Parameters: Sendable {
        public let r1: Double
        public let r2: Double
        public let nTarget: Double
        public let transferTime: Double
        public let phaseLeadDeg: Double
        public let dv1MPS: Double
        public let dv2MPS: Double
        public let x0: Double
        public let y0: Double
        public let z0: Double
        public let vx0: Double
        public let vy0: Double
        public let vz0: Double
    }

    public static func parameters(for req: RendezvousRequest) -> Parameters {
        let body = Catalog.body(req.body)
        let mu = body.mu
        let r1 = max(body.radius + req.chaserAltitudeKm, body.radius + 80.0)
        let r2 = max(body.radius + req.targetAltitudeKm, body.radius + 80.0)
        let aTrans = 0.5 * (r1 + r2)
        let transferTime = .pi * sqrt(pow(aTrans, 3.0) / mu)
        let nTarget = sqrt(mu / pow(r2, 3.0))

        let v1 = sqrt(mu / r1)
        let v2 = sqrt(mu / r2)
        let vTrans1 = sqrt(mu * (2.0 / r1 - 1.0 / aTrans))
        let vTrans2 = sqrt(mu * (2.0 / r2 - 1.0 / aTrans))
        let phaseCorr = abs(req.phaseAngleDeg) * 0.00042 // subtle phasing correction km/s
        let dv1MPS = (abs(vTrans1 - v1) + phaseCorr * 0.55) * 1000.0
        let dv2MPS = (abs(v2 - vTrans2) + phaseCorr * 0.45) * 1000.0

        let leadRad = .pi - nTarget * transferTime
        let phaseLeadDeg = leadRad * 180.0 / .pi

        // Initial relative LVLH offset (chaser below & behind target) and Clohessy-Wiltshire exact rendezvous velocity
        let x0 = r1 - r2 // radial km (negative if chaser is lower)
        let y0 = -r2 * (req.phaseAngleDeg * .pi / 180.0) * 0.028 // scaled approach corridor along-track km
        let z0 = 0.08 * sin(req.phaseAngleDeg * .pi / 180.0) // subtle cross-track km

        let tau = nTarget * transferTime
        let s = sin(tau), c = cos(tau)
        let det = 4.0 * s * (1.0 - c) - 3.0 * tau * s
        let safeDet = abs(det) > 1e-6 ? det : (det >= 0 ? 1e-6 : -1e-6)

        // Invert CW Phi_rv(tau) so r(transferTime) = (0, 0, 0) exactly at station docking corridor
        let rhsX = -(4.0 - 3.0 * c) * x0
        let rhsY = -((6.0 * (s - tau)) * x0 + y0)
        let m11 = s / nTarget
        let m12 = 2.0 * (1.0 - c) / nTarget
        let m21 = -2.0 * (1.0 - c) / nTarget
        let m22 = (4.0 * s - 3.0 * tau) / nTarget
        let invDet = 1.0 / (m11 * m22 - m12 * m21 + (abs(m11 * m22 - m12 * m21) < 1e-9 ? safeDet : 0))
        let vx0 = (m22 * rhsX - m12 * rhsY) * invDet
        let vy0 = (-m21 * rhsX + m11 * rhsY) * invDet
        let vz0 = abs(s) > 1e-5 ? (-z0 * nTarget * c / s) : (-z0 / max(transferTime, 1.0))

        return Parameters(
            r1: r1, r2: r2, nTarget: nTarget, transferTime: transferTime,
            phaseLeadDeg: phaseLeadDeg, dv1MPS: dv1MPS, dv2MPS: dv2MPS,
            x0: x0, y0: y0, z0: z0, vx0: vx0, vy0: vy0, vz0: vz0
        )
    }

    public static func status(fuelMarginMPS: Double) -> String {
        if fuelMarginMPS >= 250 { return "Nominal Capture" }
        if fuelMarginMPS >= 0 { return "Tight Margin" }
        return "Fuel Critical"
    }
}

/// Deterministic Swift CPU Clohessy-Wiltshire + Hohmann rendezvous solver.
public struct CPURendezvousSolver: RendezvousSolver {
    public let backendName = "Swift CPU"
    public let usesGPU = false

    public init() {}

    public func solve(_ request: RendezvousRequest) -> RendezvousSolution {
        let began = DispatchTime.now().uptimeNanoseconds
        let p = RendezvousCore.parameters(for: request)
        let count = request.waypointCount
        let n = p.nTarget

        var waypoints: [RendezvousWaypoint] = []
        waypoints.reserveCapacity(count)
        for i in 0..<count {
            let frac = Double(i) / Double(count - 1)
            let t = frac * p.transferTime
            let nt = n * t
            let s = sin(nt), c = cos(nt)

            let x = (4.0 - 3.0 * c) * p.x0 + (s / n) * p.vx0 + (2.0 * (1.0 - c) / n) * p.vy0
            let y = 6.0 * (s - nt) * p.x0 + p.y0 - (2.0 * (1.0 - c) / n) * p.vx0 + ((4.0 * s - 3.0 * nt) / n) * p.vy0
            let z = c * p.z0 + (s / n) * p.vz0

            let vx = 3.0 * n * s * p.x0 + c * p.vx0 + 2.0 * s * p.vy0
            let vy = 6.0 * n * (c - 1.0) * p.x0 - 2.0 * s * p.vx0 + (4.0 * c - 3.0) * p.vy0
            let vz = -n * s * p.z0 + c * p.vz0
            let speedMPS = sqrt(vx * vx + vy * vy + vz * vz) * 1000.0

            waypoints.append(RendezvousWaypoint(
                fraction: frac,
                timeSeconds: t,
                radialOffsetKm: x,
                alongTrackOffsetKm: y,
                crossTrackOffsetKm: z,
                speedMPS: speedMPS
            ))
        }

        let totalDV = p.dv1MPS + p.dv2MPS
        let margin = request.shipPropellantDeltaVMPS - totalDV
        let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
        return RendezvousSolution(
            request: request,
            transferTimeSeconds: p.transferTime,
            phaseLeadDeg: p.phaseLeadDeg,
            burn1DeltaVMPS: p.dv1MPS,
            burn2DeltaVMPS: p.dv2MPS,
            totalDeltaVMPS: totalDV,
            fuelMarginMPS: margin,
            corridorStatus: RendezvousCore.status(fuelMarginMPS: margin),
            waypoints: waypoints,
            backendName: backendName,
            usesGPU: false,
            solveTimeMs: ms
        )
    }
}
