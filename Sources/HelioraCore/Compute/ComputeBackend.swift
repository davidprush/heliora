import Foundation
import simd

/// Orbits stored as plain arrays, ready for a batched solver. Lengths are in units of the caller's choice.
public struct OrbitBatch: Sendable {
    public private(set) var axisP: [SIMD3<Float>] = []
    public private(set) var axisQ: [SIMD3<Float>] = []
    public private(set) var eccentricity: [Float] = []
    /// Mean anomaly at the batch epoch and mean motion in radians per second.
    public private(set) var meanAnomaly: [Double] = []
    public private(set) var meanMotion: [Double] = []
    public init() {}
    public var count: Int { eccentricity.count }

    public mutating func append(semiMajorAxis a: Double, eccentricity e: Double, inclination: Double, node: Double, periapsis: Double, meanAnomaly m: Double, meanMotion n: Double) {
        let (p, q) = OrbitalElements(semiMajorAxis: a, eccentricity: e, inclination: inclination, ascendingNode: node, argumentOfPeriapsis: periapsis, trueAnomaly: 0, mu: 1).basis
        axisP.append((p * a).float); axisQ.append((q * a * sqrt(1 - e * e)).float)
        eccentricity.append(Float(e)); meanAnomaly.append(m); meanMotion.append(n)
    }

    /// Wrapped in double precision, because single precision cannot hold five centuries of turns.
    public func anomalies(at seconds: Double) -> [Float] {
        (0..<count).map { Float(remainder(meanAnomaly[$0] + meanMotion[$0] * seconds, 2 * .pi)) }
    }
}

/// Batched mathematics for swarms, belts and predicted paths. This is array arithmetic only.
public protocol ComputeBackend: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    func positions(_ batch: OrbitBatch, at seconds: Double) throws -> [SIMD3<Float>]
    /// Acceleration at each point from sources given as (x, y, z, mu).
    func accelerations(at points: [SIMD3<Float>], sources: [SIMD4<Float>]) throws -> [SIMD3<Float>]
}

/// Fixed Newton steps shared by every backend, so results agree to rounding.
public let keplerIterations = 7

/// Plain Swift solver. It gives bit-identical results on every run.
public final class CPUComputeBackend: ComputeBackend {
    public let name = "Swift CPU (deterministic)"
    public let usesGPU = false
    public init() {}

    public func positions(_ batch: OrbitBatch, at seconds: Double) -> [SIMD3<Float>] {
        let M = batch.anomalies(at: seconds)
        return (0..<batch.count).map { i in
            let e = batch.eccentricity[i], m = M[i]
            var E = m + e * sin(m)
            for _ in 0..<keplerIterations { E -= (E - e * sin(E) - m) / (1 - e * cos(E)) }
            return (cos(E) - e) * batch.axisP[i] + sin(E) * batch.axisQ[i]
        }
    }

    public func accelerations(at points: [SIMD3<Float>], sources: [SIMD4<Float>]) -> [SIMD3<Float>] {
        points.map { p in
            var g = SIMD3<Float>.zero
            for s in sources {
                let d = SIMD3(s.x, s.y, s.z) - p, r2 = max(simd_length_squared(d), 1e-12)
                g += s.w / (r2 * r2.squareRoot()) * d
            }
            return g
        }
    }
}

public enum ComputePreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic, gpu, cpu
    public var id: String { rawValue }
    public var title: String {
        switch self { case .automatic: "Automatic"; case .gpu: "MLX GPU"; case .cpu: "Swift CPU" }
    }

    /// HELIORA_COMPUTE=cpu, or a file named cpu-only in the app's support folder, keeps a machine on the CPU solver.
    public func resolved(environment: [String: String] = ProcessInfo.processInfo.environment, support: URL? = ComputePreference.supportFolder) -> ComputePreference {
        if environment["HELIORA_COMPUTE"]?.lowercased() == "cpu" { return .cpu }
        if let support, FileManager.default.fileExists(atPath: support.appendingPathComponent("cpu-only").path) { return .cpu }
        return self
    }
    public static var supportFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("Heliora", isDirectory: true)
    }
}
