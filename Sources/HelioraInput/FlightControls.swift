import Foundation
import HelioraCore

/// Things a key or button does once per press.
public enum ControlAction: String, CaseIterable, Codable, Hashable, Sendable {
    case toggleSAS, nextTarget, previousTarget, warpUp, warpDown, cutThrottle, fullThrottle, cycleCamera, pause, executeNode, beginTransfer
    case toggleGear, hover, land, takeOff, ascend
    case prograde, retrograde, normal, antinormal, radialOut, radialIn, faceTarget
    case toggleRadiators, toggleRadar, nextContact, faceContact, fire, takeAdvice
    /// Tours and presets.
    case showcase, nextStop, previousStop, leaveScene
    /// The readings of Metal and MLX.
    case machine
    /// The next page on a screen of the flight deck, the sound switch, and a walk outside.
    case pagePort, pageMiddle, pageStarboard, mute, outside
    /// Only taken while a tour or a preset is on, so other pages keep the arrow and Escape keys.
    public var isForScenes: Bool { self == .nextStop || self == .previousStop || self == .leaveScene }
}

/// Axes that act while a key is held.
public enum HeldControl: String, CaseIterable, Codable, Hashable, Sendable {
    case pitchDown, pitchUp, yawLeft, yawRight, rollLeft, rollRight, throttleUp, throttleDown, forward, back, left, right, up, down
}

/// macOS virtual key codes, so controls stay in place on every keyboard layout.
public struct KeyMap: Codable, Hashable, Sendable {
    public var held: [UInt16: HeldControl] = [
        13: .pitchDown, 1: .pitchUp, 0: .yawLeft, 2: .yawRight, 12: .rollLeft, 14: .rollRight,
        34: .forward, 40: .back, 38: .left, 37: .right, 32: .up, 31: .down
    ]
    public var pressed: [UInt16: ControlAction] = [
        49: .toggleSAS, 48: .nextTarget, 47: .warpUp, 43: .warpDown, 7: .cutThrottle, 6: .fullThrottle, 8: .cycleCamera, 35: .pause, 45: .executeNode, 17: .beginTransfer,
        18: .prograde, 19: .retrograde, 20: .normal, 21: .antinormal, 23: .radialOut, 22: .radialIn, 26: .faceTarget,
        15: .toggleRadiators, 5: .toggleRadar, 9: .nextContact, 11: .faceContact, 3: .fire, 4: .takeAdvice,
        16: .toggleGear, 46: .hover, 28: .land, 25: .takeOff, 29: .ascend,
        124: .nextStop, 123: .previousStop, 53: .leaveScene, 42: .machine,
        33: .pagePort, 24: .pageMiddle, 30: .pageStarboard, 50: .mute, 41: .outside
    ]
    public init() {}
}

public struct ControlSettings: Codable, Hashable, Sendable {
    public var keyboardEnabled = true
    public var controllerEnabled = true
    /// Stick travel ignored around the centre, 0 to 0.5.
    public var deadzone = 0.12
    /// 0.2 to 2.
    public var sensitivity = 1.0
    public var invertPitch = false
    public var mouseSensitivity = 1.0
    public init() {}
}

/// Stick positions as they come from a controller, -1 to 1. Triggers run from 0 to 1.
public struct StickState: Hashable, Sendable {
    public var leftX = 0.0, leftY = 0.0, rightX = 0.0, rightY = 0.0, leftTrigger = 0.0, rightTrigger = 0.0
    /// While held, the right stick moves the ship sideways instead of the camera.
    public var translate = false
    public init(leftX: Double = 0, leftY: Double = 0, rightX: Double = 0, rightY: Double = 0, leftTrigger: Double = 0, rightTrigger: Double = 0, translate: Bool = false) {
        self.leftX = leftX; self.leftY = leftY; self.rightX = rightX; self.rightY = rightY; self.leftTrigger = leftTrigger; self.rightTrigger = rightTrigger; self.translate = translate
    }
}

public struct ControlFrame: Hashable, Sendable {
    public var flight = FlightInput()
    /// Throttle change per second.
    public var throttleRate = 0.0
    /// Camera turn in radians per second.
    public var cameraYaw = 0.0, cameraPitch = 0.0
}

/// Pure mapping from devices to flight demand.
public enum InputMapper {
    /// Removes the dead centre and keeps full travel at the edge.
    public static func shape(_ x: Double, deadzone: Double) -> Double {
        let d = deadzone.clamped(0, 0.9), a = abs(x)
        guard a > d else { return 0 }
        let t = min(1, (a - d) / (1 - d))
        return (x < 0 ? -1 : 1) * t * (0.4 + 0.6 * t)
    }

    /// Shift raises and Control lowers the throttle.
    public static func keyboard(_ keys: Set<UInt16>, shift: Bool, control: Bool, map: KeyMap, settings: ControlSettings) -> ControlFrame {
        var f = ControlFrame()
        guard settings.keyboardEnabled else { return f }
        let on = Set(keys.compactMap { map.held[$0] })
        func axis(_ plus: HeldControl, _ minus: HeldControl) -> Double { (on.contains(plus) ? 1 : 0) - (on.contains(minus) ? 1 : 0) }
        let flip: Double = settings.invertPitch ? -1 : 1
        // Positive pitch about +y lowers the nose, positive yaw about +z turns to port, positive roll about +x drops starboard.
        f.flight.rotation = Vec3(axis(.rollRight, .rollLeft), axis(.pitchDown, .pitchUp) * flip, axis(.yawLeft, .yawRight)) * min(1, settings.sensitivity)
        f.flight.translation = Vec3(axis(.forward, .back), axis(.left, .right), axis(.up, .down))
        f.throttleRate = 0.6 * ((shift || on.contains(.throttleUp) ? 1 : 0) - (control || on.contains(.throttleDown) ? 1 : 0))
        return f
    }

    public static func controller(_ s: StickState, settings: ControlSettings) -> ControlFrame {
        var f = ControlFrame()
        guard settings.controllerEnabled else { return f }
        func shaped(_ v: Double) -> Double { (shape(v, deadzone: settings.deadzone) * settings.sensitivity).clamped(-1, 1) }
        let flip: Double = settings.invertPitch ? -1 : 1
        if s.translate {
            f.flight.translation = Vec3(shaped(s.leftY), -shaped(s.rightX), shaped(s.rightY))
            f.flight.rotation = Vec3(shaped(s.leftX), 0, 0)
        } else {
            f.flight.rotation = Vec3(0, shaped(s.leftY) * flip, -shaped(s.leftX))
            f.cameraYaw = -shaped(s.rightX) * 1.8; f.cameraPitch = -shaped(s.rightY) * 1.4
        }
        f.throttleRate = 0.7 * (shape(s.rightTrigger, deadzone: 0.05) - shape(s.leftTrigger, deadzone: 0.05))
        return f
    }

    public static func merge(_ a: ControlFrame, _ b: ControlFrame) -> ControlFrame {
        func limit(_ v: Vec3) -> Vec3 { v.clamped(lowerBound: Vec3(repeating: -1), upperBound: Vec3(repeating: 1)) }
        var f = ControlFrame()
        f.flight.rotation = limit(a.flight.rotation + b.flight.rotation)
        f.flight.translation = limit(a.flight.translation + b.flight.translation)
        f.throttleRate = (a.throttleRate + b.throttleRate).clamped(-1, 1)
        f.cameraYaw = a.cameraYaw + b.cameraYaw; f.cameraPitch = a.cameraPitch + b.cameraPitch
        return f
    }
}
