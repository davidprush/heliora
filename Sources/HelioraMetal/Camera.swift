import Foundation
import HelioraCore
import simd

public enum CameraPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case chase, orbit, cockpit, docking, eva, surface, flyby, planet, target, map
    public var id: String { rawValue }
    public var title: String {
        switch self { case .chase: "Chase"; case .orbit: "Orbit"; case .cockpit: "Cockpit"; case .docking: "Docking"; case .eva: "EVA"; case .surface: "Rover"; case .flyby: "Flyby"; case .planet: "Planet"; case .target: "Target"; case .map: "Map" }
    }
}

/// User-controlled part of a camera. Distance is metres around the ship and scene units in the orrery.
public struct CameraRig: Hashable, Sendable {
    public var preset: CameraPreset
    public var yaw: Double
    public var pitch: Double
    public var distance: Double
    /// Vertical field of view in degrees.
    public var fieldOfView: Double
    public init(preset: CameraPreset = .chase, yaw: Double = 0, pitch: Double = 0, distance: Double = 125, fieldOfView: Double = 46) {
        self.preset = preset; self.yaw = yaw; self.pitch = pitch; self.distance = distance; self.fieldOfView = fieldOfView
    }

    public static func flight(_ preset: CameraPreset) -> CameraRig {
        switch preset {
        case .chase: CameraRig(preset: .chase, yaw: 0.62, pitch: 0.34, distance: 118)
        case .orbit: CameraRig(preset: .orbit, yaw: 0.9, pitch: 0.35, distance: 140)
        case .cockpit: CameraRig(preset: .cockpit, pitch: 0.15, distance: 0, fieldOfView: 62)
        case .docking: CameraRig(preset: .docking, yaw: 0, pitch: 0, distance: 18, fieldOfView: 44)
        case .eva: CameraRig(preset: .eva, yaw: 0.4, pitch: 0.15, distance: 8.5, fieldOfView: 52)
        case .flyby: CameraRig(preset: .flyby, yaw: 0.52, pitch: 0.16, distance: 148, fieldOfView: 52)
        case .planet: CameraRig(preset: .planet, yaw: 0.42, pitch: 0.30, distance: 120)
        case .target: CameraRig(preset: .target, yaw: 0.35, pitch: 0.22, distance: 110)
        case .surface: CameraRig(preset: .surface, yaw: 0.75, pitch: 0.10, distance: 74, fieldOfView: 52)
        case .map: CameraRig(preset: .map, yaw: -0.9, pitch: 0.62, distance: 290, fieldOfView: 46)
        }
    }
    public static let orrery = CameraRig(preset: .orbit, yaw: -1.9, pitch: 0.50, distance: 122, fieldOfView: 24)

    public mutating func drag(x: Double, y: Double) {
        yaw -= x * 0.006
        pitch = (pitch + y * 0.006).clamped(-1.5, 1.5)
    }
    public mutating func zoom(_ factor: Double, in range: ClosedRange<Double>) { distance = (distance * factor).clamped(range.lowerBound, range.upperBound) }
}

/// A resolved camera: where it is and which way it looks.
public struct CameraPose: Sendable {
    public var position: Vec3
    public var forward: Vec3
    public var right: Vec3
    public var up: Vec3
    public var fieldOfView: Double
    public var near: Double

    public init(position: Vec3, forward: Vec3, up hint: Vec3, fieldOfView: Double, near: Double) {
        self.position = position; self.near = near; self.fieldOfView = fieldOfView
        self.forward = forward.normalizedOrZero
        let side = self.forward.cross(hint)
        right = side.length > 1e-6 ? side.normalizedOrZero : self.forward.anyPerpendicular
        up = right.cross(self.forward)
    }

    func uniforms(size: SIMD2<Float>) -> FrameUniforms {
        let ty = Float(tan(fieldOfView.radians / 2)), tx = ty * size.x / size.y, r = right.float, u = up.float, f = forward.float
        var out = FrameUniforms()
        // Reversed depth with no far plane: depth is near / distance.
        out.viewProjection = simd_float4x4(columns: (SIMD4(r.x / tx, u.x / ty, 0, f.x), SIMD4(r.y / tx, u.y / ty, 0, f.y), SIMD4(r.z / tx, u.z / ty, 0, f.z), SIMD4(0, 0, Float(near), 0)))
        out.right = SIMD4(r, tx); out.up = SIMD4(u, ty); out.forward = SIMD4(f, Float(near))
        out.viewport = SIMD4(size.x, size.y, 1 / size.x, 1 / size.y)
        return out
    }

    /// Position on screen in 0...1 from the top left, or nil behind the camera.
    public func project(_ relative: Vec3, aspect: Double) -> SIMD2<Double>? {
        let z = relative.dot(forward)
        guard z > near else { return nil }
        let ty = tan(fieldOfView.radians / 2)
        return SIMD2(0.5 + relative.dot(right) / z / (ty * aspect) / 2, 0.5 - relative.dot(up) / z / ty / 2)
    }
}
