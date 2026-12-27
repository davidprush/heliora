import Foundation

/// Finds moments when the light is right.
public enum SunClock {
    /// The first time from the start of the simulation, or after another moment, when the Sun stands at a height, in degrees, over a place.
    public static func time(_ id: BodyID, _ d: Vec3, sun wanted: Double, evening: Bool, after start: SimulationTime = .campaignStart) -> SimulationTime {
        let body = Catalog.body(id), day = min(body.dayLength, 400 * Astro.day), step = day / 720
        func elevation(_ t: SimulationTime) -> Double { let p = Ephemeris.state(of: id, at: t).position; return 90 - acos(body.orientation(at: t).act(d).dot(-p.normalizedOrZero).clamped(-1, 1)).degrees }
        var best = start, least = Double.infinity, last = elevation(start)
        // Near the poles the wanted Sun may only come in another season.
        for season in 0..<16 where least > 4 {
            let from = start + Double(season) * 1.9 * 365.25 * Astro.day
            last = elevation(from)
            for i in 1...760 {
                let t = from + step * Double(i), e = elevation(t), score = abs(e - wanted) + ((e < last) == evening ? 0 : 30)
                if score < least { least = score; best = t }
                last = e
            }
        }
        return best
    }

    /// The first time after a moment when a moon stands at an angle from the Sun, in degrees, as seen from its planet. It is measured ahead of the Sun along the orbit.
    public static func elongation(of moon: BodyID, _ wanted: Double, after start: SimulationTime) -> SimulationTime {
        let body = Catalog.body(moon), host = body.parent!, step = body.periodDays * Astro.day / 720
        var best = start, least = Double.infinity
        for i in 0..<800 {
            let sky = EphemerisSnapshot(time: start + step * Double(i)), rel = sky[moon] - sky[host], sun = -sky[host].position, axis = rel.position.cross(rel.velocity).normalizedOrZero
            let angle = atan2(sun.cross(rel.position).dot(axis), sun.dot(rel.position)).degrees, miss = abs(remainder(angle - wanted, 360))
            if miss < least { least = miss; best = sky.time }
        }
        return best
    }
}
