import Foundation
import simd

/// A flight along a set path, for the showcase scenes that move. The path is fixed to the turning world, or to the turning ring, and is smooth in place and speed.
public struct SkimFlight: Sendable {
    public let body: BodyID, start: SimulationTime
    /// Length of one run.
    public let seconds: Double
    /// Places in km in the world's own axes, one for each second, with a few beyond the end. Empty for the ring.
    private let nodes: [Vec3]
    /// Lowest height over the ground along the path in km.
    public let lowest: Double
    /// How far the nose is held above the path in degrees, to meet the air belly first.
    public private(set) var nose = 0.0

    // MARK: Paths

    /// Just over the plane of Saturn's B ring, a little faster than the ice.
    public static func rings(_ start: SimulationTime) -> SkimFlight { SkimFlight(body: .saturn, start: start, seconds: 240, nodes: [], lowest: 0) }

    /// Down through the cumulus of the western Pacific and out under it.
    public static let clouds: SkimFlight = {
        let id = BodyID.earth, r = Catalog.body(id).radius, d = SurfacePoint(latitude: 8, longitude: 140).direction, t = SunClock.time(id, d, sun: 27, evening: false)
        let ground = GroundModel.of(id)!, seconds = 110.0, speed = 0.21, heading = 25.0.radians
        let nodes = (0..<Int(seconds) + 5).map { i -> Vec3 in
            let s = Double(i - 1), far = speed * s / r, p = SurfacePoint(latitude: 8 + (far * cos(heading)).degrees, longitude: 140 + (far * sin(heading) / cos(8.0.radians)).degrees).direction
            let share = (s / seconds).clamped(0, 1), high = 5.6 + (0.75 - 5.6) * Ease.cubic(share)
            return p * (r + max(ground.height(p), 0) + high)
        }
        return SkimFlight(body: id, start: t, seconds: seconds, nodes: nodes, lowest: 0.75)
    }()

    /// Along the floor of Coprates Chasma, the long canyon of Valles Marineris, close under its walls.
    public static let canyon: SkimFlight = {
        let id = BodyID.mars, r = Catalog.body(id).radius, ground = GroundModel.of(id)!, seconds = 120.0, speed = 0.30, count = Int(seconds) + 5, first = 303.35
        let step = (speed / r).degrees / cos(14.0.radians)
        func direction(_ la: Double, _ lo: Double) -> Vec3 { SurfacePoint(latitude: la, longitude: lo).direction }
        func smooth(_ x: [Double], _ wide: Int) -> [Double] { x.indices.map { i in let a = max(0, i - wide), b = min(x.count - 1, i + wide); return x[a...b].reduce(0, +) / Double(b - a + 1) } }
        // The lowest ground across the canyon, then a line that follows it gently and swings from side to side.
        let floor = (0..<count).map { i -> Double in
            let lo = first + Double(i - 1) * step
            return stride(from: -14.6, through: -13.4, by: 0.02).min { ground.height(direction($0, lo)) < ground.height(direction($1, lo)) }!
        }
        let line = smooth(smooth(floor, 16), 12).enumerated().map { $1 + 0.045 * sin(Double($0) * 2 * .pi / 52) }
        let ways = line.indices.map { direction(line[$0], first + Double($0 - 1) * step) }, heights = ways.map(ground.height)
        // High enough for the highest ground within a second and a half.
        let tops = heights.indices.map { i in heights[max(0, i - 2)...min(heights.count - 1, i + 2)].max()! }, over = smooth(smooth(tops, 5), 4)
        let clear = over.indices.map { max(over[$0], tops[$0] - 0.06) + 0.24 }, path = smooth(clear, 2)
        return SkimFlight(body: id, start: SunClock.time(id, ways[count / 2], sun: 21, evening: true), seconds: seconds, nodes: zip(ways, path).map { $0 * (r + $1) }, lowest: zip(path, heights).map { $0 - $1 }.min()!)
    }()

    /// Down from orbit through the hottest part of the air, flown with the real pull, drag and heating of each world.
    public static func entry(_ id: BodyID) -> SkimFlight? { entries[id] }
    private static let entries: [BodyID: SkimFlight] = [
        .earth: fall(.earth, speed: 7.72, steep: 1.7, glide: 0.42, over: (36, 14), heading: 98, sun: 5, seconds: 180), .mars: fall(.mars, speed: 5.9, steep: 12, glide: 0.42, over: (-10, 284), heading: 84, sun: 9, seconds: 150),
        .titan: fall(.titan, speed: 6.4, steep: 34.5, glide: 0.42, over: (52, 292), heading: 60, sun: 16, seconds: 180), .venus: fall(.venus, speed: 9.4, steep: 4.2, glide: 0.42, over: (12, 196), heading: 80, sun: 6, seconds: 130)]
    private static func fall(_ id: BodyID, speed: Double, steep: Double, glide: Double, over place: (Double, Double), heading: Double, sun: Double, seconds: Double) -> SkimFlight {
        let b = Catalog.body(id), air = AtmosphereProfile.of(id)!, R = b.radius, nose = 38.0, load = Aerodynamics.loading(mass: 420_000, angle: nose)
        // Height, speed and slope over a round world, with some lift held upwards.
        var r = R + air.top, v = speed, g = -steep.radians, far = 0.0, t = 0.0, hot = 0.0, peak = 0
        var track: [(Double, Double)] = []
        while t < 1200, r > R + 12 {
            let dt = 0.05, q = 500 * air.density(at: r - R) * v * v / load, pull = b.mu / (r * r)
            if Int((t / dt).rounded()) % 20 == 0 { track.append((r, far)); let h = Aerodynamics.heating(density: air.density(at: r - R), speed: v * 1000, constant: air.heating); if h > hot { hot = h; peak = track.count - 1 } }
            v += (-q - pull * sin(g)) * dt; g += (glide * q / v - (pull / v - v / r) * cos(g)) * dt
            r += v * sin(g) * dt; far += v * cos(g) / r * dt; t += dt
        }
        // The run starts before the hottest moment and goes on while the glow fades.
        let need = Int(seconds) + 5, first = max(0, min(peak - Int(seconds * 0.45), track.count - need)), part = Array(track[first..<min(first + need, track.count)]), middle = part[part.count / 2].1
        let d = SurfacePoint(latitude: place.0, longitude: place.1).direction, north = (Vec3(0, 0, 1) - d * d.z).normalizedOrZero, east = north.cross(d), way = north * cos(heading.radians) + east * sin(heading.radians)
        let nodes = part.map { (d * cos($0.1 - middle) + way * sin($0.1 - middle)) * $0.0 }, ground = GroundModel.of(id)!
        var f = SkimFlight(body: id, start: SunClock.time(id, d, sun: sun, evening: true), seconds: min(seconds, Double(part.count - 5)), nodes: nodes, lowest: nodes.map { $0.length - R - ground.height($0.normalizedOrZero) }.min()!)
        f.nose = nose
        return f
    }

    // MARK: Flying

    /// The turn of the path in km/s², averaged over the four seconds to each side, so that the ship rolls into a bend without a jerk.
    private func steadyBend(at u: Double) -> Vec3 {
        var sum = Vec3.zero, share = 0.0
        for j in max(1, Int(u) - 4)...min(nodes.count - 2, Int(u) + 5) {
            let x = abs(Double(j) - u) / 4; guard x < 1 else { continue }
            let w = 0.5 + 0.5 * cos(Double.pi * x)
            sum = sum + (nodes[j + 1] - nodes[j] * 2 + nodes[j - 1]) * w; share += w
        }
        return share > 0 ? sum * (1 / share) : .zero
    }

    /// The ship at a moment of the run, in seconds from its start.
    public func ship(at s: Double, like old: ShipState) -> ShipState {
        let world = Catalog.body(body), t = start + s
        var ship = old
        ship.reference = body; ship.angularVelocity = .zero; ship.throttle = 0
        guard !nodes.isEmpty else {
            let r = 112_400.0, pole = world.pole, sun = (-Ephemeris.state(of: body, at: start).position).normalizedOrZero, flat = (sun - pole * sun.dot(pole)).normalizedOrZero, side = pole.cross(flat), lit = pole * (sun.dot(pole) < 0 ? -1 : 1)
            let rate = sqrt(world.mu / (r * r * r)), fast = 0.026, a = 1.05 + (rate + fast / r) * s, out = flat * cos(a) + side * sin(a), along = pole.cross(out), wave = 2 * Double.pi / 48
            let lift = 0.046 + 0.022 * cos(wave * s), rise = -0.022 * wave * sin(wave * s)
            ship.local = StateVector(position: out * r + lit * lift, velocity: along * (rate * r + fast) + lit * rise)
            ship.attitude = .looking(along: along, up: (lit + out * 0.30 * sin(wave * s)).normalizedOrZero)
            return ship
        }
        let u = s.clamped(0, seconds) + 1, i = min(Int(u), nodes.count - 3), f = u - Double(i), a = nodes[max(i - 1, 0)], b = nodes[i], c = nodes[i + 1], d = nodes[i + 2]
        // A cubic spline that stays smooth in its bends.
        let place = (a * ((1 - f) * (1 - f) * (1 - f)) + b * (3 * f * f * f - 6 * f * f + 4) + c * (-3 * f * f * f + 3 * f * f + 3 * f + 1) + d * (f * f * f)) / 6
        let speed = (a * (-(1 - f) * (1 - f)) + b * (3 * f * f - 4 * f) + c * (-3 * f * f + 2 * f + 1) + d * (f * f)) / 2
        let turn = world.orientation(at: t), up = place.normalizedOrZero, way = speed.normalizedOrZero, left = up.cross(way).normalizedOrZero
        let bank = nose > 0 ? 0.10 * sin(s * 0.11) : 0.26 * tanh(steadyBend(at: u).dot(left) * 1000 / 26), over = (up - way * up.dot(way)).normalizedOrZero, ahead = way * cos(nose.radians) + over * sin(nose.radians)
        let p = turn.act(place)
        ship.local = StateVector(position: p, velocity: turn.act(speed) + (world.pole * (world.spin.radians / Astro.day)).cross(p))
        ship.attitude = .looking(along: turn.act(ahead), up: turn.act(up * cos(bank) + left * sin(bank)))
        return ship
    }
}

extension Simulation {
    /// Puts the ship at a moment of a set path, with all its readings.
    public func follow(_ f: SkimFlight, at s: Double) {
        setTime(f.start + s)
        ship = f.ship(at: s, like: ship)
        surface = SurfaceState()
        updateReadings()
    }
}
