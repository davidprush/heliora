import Foundation
import simd

/// Curves that start and stop gently.
public enum Ease {
    /// Cubic Hermite step from 0 to 1. Speed is zero at both ends.
    public static func cubic(_ x: Double) -> Double { let t = x.clamped(0, 1); return t * t * (3 - 2 * t) }
    /// Quintic step from 0 to 1. Speed and acceleration are zero at both ends.
    public static func quintic(_ x: Double) -> Double { let t = x.clamped(0, 1); return t * t * t * (t * (t * 6 - 15) + 10) }
    public static func quintic(_ x: Double, from a: Double, to b: Double) -> Double { quintic((x - a) / (b - a)) }
    public static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    /// Even steps in scale, for distances that span many sizes.
    public static func mixScale(_ a: Double, _ b: Double, _ t: Double) -> Double { a * pow(b / a, t) }
}

/// Where a camera is and which way it looks, in the heliocentric frame. Field of view is vertical, in degrees.
public struct Viewpoint: Sendable, Hashable {
    public var position: Vec3, forward: Vec3, up: Vec3
    public var fieldOfView: Double
    public init(position: Vec3, forward: Vec3, up: Vec3, fieldOfView: Double) { self.position = position; self.forward = forward; self.up = up; self.fieldOfView = fieldOfView }
    /// Turns +x to the view and +z to the top of the picture.
    public var attitude: simd_quatd { .looking(along: forward, up: up) }
}

/// A camera place described by what it shows, so it stays right as the bodies move.
public struct ViewShot: Sendable, Hashable {
    public enum Place: Sendable, Hashable {
        /// Angles in degrees. Phase 0 sees the sunlit face and 180 the night side. Tilt lifts the camera over the Sun's plane.
        /// Around the Sun itself the phase is an ecliptic longitude and the tilt an ecliptic latitude.
        case sunward(phase: Double, tilt: Double)
        /// Over a place that turns with the body, in degrees.
        case ground(latitude: Double, longitude: Double)
        /// Behind the body as seen from another one, raised by an angle, and turned about the line between them.
        case beyond(BodyID, angle: Double, turn: Double)
        /// Where the body stands below a place in the sky, by an angle.
        case under(Aim, angle: Double)
    }
    public enum Aim: Sendable, Hashable {
        case anchor
        case body(BodyID)
        /// Part of the way down a comet's ion tail.
        case tail(Double)
        /// A place among the stars in degrees, with celestial north or the pole of the ecliptic at the top.
        case sky(ra: Double, dec: Double)
        case zodiac(longitude: Double, latitude: Double)

        /// Direction and top of the picture for a place among the stars.
        var star: (direction: Vec3, up: Vec3)? {
            switch self { case .sky(let ra, let dec): (SkyFrame.direction(ra: ra, dec: dec), SkyFrame.celestialPole); case .zodiac(let l, let b): (SkyFrame.direction(longitude: l, latitude: b), Vec3(0, 0, 1)); default: nil }
        }
        /// Turned by degrees along and across the grid of its system.
        func turned(_ along: Double, _ across: Double) -> Aim {
            func round(_ x: Double) -> Double { let r = x.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
            switch self { case .sky(let a, let b): return .sky(ra: round(a + along), dec: (b + across).clamped(-88, 88)); case .zodiac(let a, let b): return .zodiac(longitude: round(a + along), latitude: (b + across).clamped(-88, 88)); default: return self }
        }
        func mixed(_ o: Aim, _ t: Double) -> Aim {
            switch (self, o) {
            case (.sky(let a, let b), .sky(let c, let d)), (.zodiac(let a, let b), .zodiac(let c, let d)): turned(remainder(c - a, 360) * t, (d - b) * t)
            case (.tail(let p), .tail(let q)): .tail(p + (q - p) * t)
            default: o
            }
        }
    }
    public var anchor: BodyID
    public var place: Place
    /// Kilometres from the anchor's centre.
    public var distance: Double
    public var aim: Aim
    /// Where the aim sits in the picture, in half heights right and up from the middle.
    public var shift: SIMD2<Double>
    public var fieldOfView: Double

    public init(_ anchor: BodyID, _ place: Place, distance: Double, aim: Aim = .anchor, shift: SIMD2<Double> = .zero, field: Double = 46) {
        self.anchor = anchor; self.place = place; self.distance = distance; self.aim = aim; self.shift = shift; fieldOfView = field
    }
    /// Distance in radii of the anchor.
    public init(_ anchor: BodyID, _ place: Place, radii: Double, aim: Aim = .anchor, shift: SIMD2<Double> = .zero, field: Double = 46) {
        self.init(anchor, place, distance: radii * Catalog.body(anchor).radius, aim: aim, shift: shift, field: field)
    }

    /// Camera place relative to the anchor, and the top of the picture.
    public func offset(in sky: EphemerisSnapshot) -> (offset: Vec3, up: Vec3) {
        let here = sky[anchor].position
        let pole = anchor == .sol ? Vec3(0, 0, 1) : Catalog.body(anchor).pole
        switch place {
        case .sunward(let phase, let tilt):
            let a = phase.radians, b = tilt.radians
            if anchor == .sol { return (Vec3(cos(a) * cos(b), sin(a) * cos(b), sin(b)) * distance, pole) }
            let sun = (-here).normalizedOrZero, side = pole.cross(sun).normalizedOrZero, high = sun.cross(side)
            return (((sun * cos(a) + side * sin(a)) * cos(b) + high * sin(b)) * distance, pole)
        case .ground(let latitude, let longitude):
            return (Catalog.body(anchor).orientation(at: sky.time).act(Landmark.direction(latitude: latitude, longitude: longitude)) * distance, pole)
        case .beyond(let id, let angle, let turn):
            let d = (sky[id].position - here).normalizedOrZero, flat = pole - d * pole.dot(d), rise = flat.length > 1e-6 ? flat.normalizedOrZero : d.anyPerpendicular, side = d.cross(rise)
            let lift = rise * cos(turn.radians) + side * sin(turn.radians)
            return ((lift * sin(angle.radians) - d * cos(angle.radians)) * distance, lift)
        case .under(let aim, let angle):
            guard let s = aim.star else { return (pole * distance, pole) }
            let top = (s.up - s.direction * s.up.dot(s.direction)).normalizedOrZero
            return ((top * sin(angle.radians) - s.direction * cos(angle.radians)) * distance, s.up)
        }
    }

    public func viewpoint(in sky: EphemerisSnapshot) -> Viewpoint {
        let here = sky[anchor].position, (offset, top0) = offset(in: sky), up = aim.star?.up ?? top0
        let to: Vec3 = switch aim {
        case .anchor: -offset
        case .body(let id): sky[id].position - here - offset
        case .tail(let share): CometTails(anchor, in: sky).ion * share - offset
        case .sky, .zodiac: aim.star!.direction
        }
        let forward = to.normalizedOrZero, right = forward.cross(up).normalizedOrZero, top = right.cross(forward), k = tan(fieldOfView.radians / 2)
        return Viewpoint(position: here + offset, forward: (forward - right * shift.x * k - top * shift.y * k).normalizedOrZero, up: up, fieldOfView: fieldOfView)
    }

    /// Part of the way to another shot of the same kind. Distances change in even steps of scale.
    public func mixed(with b: ViewShot, _ t: Double) -> ViewShot {
        func m(_ x: Double, _ y: Double) -> Double { Ease.mix(x, y, t) }
        var s = self
        switch (place, b.place) {
        case (.sunward(let p, let q), .sunward(let p2, let q2)): s.place = .sunward(phase: m(p, p2), tilt: m(q, q2))
        case (.ground(let p, let q), .ground(let p2, let q2)): s.place = .ground(latitude: m(p, p2), longitude: m(q, q2))
        case (.beyond(let id, let p, let q), .beyond(_, let p2, let q2)): s.place = .beyond(id, angle: m(p, p2), turn: m(q, q2))
        case (.under(let a, let p), .under(let c, let q)): s.place = .under(a.mixed(c, t), angle: m(p, q))
        default: return t < 0.5 ? self : b
        }
        if aim.star != nil || b.aim.star != nil {
            // Slides over the sky, with the field in even steps of scale.
            guard aim.star != nil, b.aim.star != nil else { return t < 0.5 ? self : b }
            s.aim = aim.mixed(b.aim, t); s.distance = Ease.mixScale(distance, b.distance, t); s.fieldOfView = Ease.mixScale(fieldOfView, b.fieldOfView, t)
            return s
        }
        if case .tail = aim, case .tail = b.aim { s.aim = aim.mixed(b.aim, t) }
        s.distance = Ease.mixScale(distance, b.distance, t)
        s.shift = shift + (b.shift - shift) * t
        s.fieldOfView = m(fieldOfView, b.fieldOfView)
        return s
    }

    /// Turns the camera around the body, in radians, for a viewer with a mouse.
    public mutating func drag(yaw: Double, pitch: Double) {
        // An observer of the stars turns the view and stays in place. A narrow field turns slowly.
        if aim.star != nil { let k = min(1, fieldOfView / 46); aim = aim.turned(-yaw.degrees * k, pitch.degrees * k); return }
        switch place {
        case .under: break
        case .sunward(let p, let t): place = .sunward(phase: p + yaw.degrees, tilt: (t + pitch.degrees).clamped(-85, 85))
        case .ground(let la, let lo): place = .ground(latitude: (la + pitch.degrees).clamped(-85, 85), longitude: lo + yaw.degrees)
        case .beyond(let id, let a, let t): place = .beyond(id, angle: (a + pitch.degrees).clamped(2, 178), turn: t + yaw.degrees)
        }
    }
    /// Moves nearer or farther. The camera stays outside the body and inside the Solar System.
    public mutating func zoom(_ factor: Double) {
        // Among the stars only the field can change.
        if aim.star != nil { fieldOfView = (fieldOfView * factor).clamped(0.3, 100); return }
        distance = (distance * factor).clamped(Catalog.body(anchor).radius * 1.22, 60 * Astro.au)
    }
}
