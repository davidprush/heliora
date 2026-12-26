import Foundation

/// Something worth watching, found with the same ephemeris that flies the ship.
public struct SkyEvent: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case lunarEclipse, solarEclipse, shadowTransit, transit, opposition, perihelion }
    public var kind: Kind
    /// Where to look, and the other body that takes part.
    public var body: BodyID, other: BodyID?
    public var time: SimulationTime
    public var title: String, detail: String
    public var id: String { "\(kind.rawValue)-\(body.rawValue)-\(other?.rawValue ?? "")" }
}

public enum SkyEvents {
    /// The next event of each kind after a moment, soonest first.
    public static func upcoming(after start: SimulationTime) -> [SkyEvent] {
        var all: [SkyEvent?] = [
            eclipse(on: .moon, by: .earth, after: start), eclipse(on: .earth, by: .moon, after: start), eclipse(on: .jupiter, by: .io, after: start), eclipse(on: .jupiter, by: .ganymede, after: start),
            transit(of: .mercury, after: start), transit(of: .venus, after: start)
        ]
        all += [BodyID.mars, .jupiter, .saturn].map { opposition(of: $0, after: start) }
        all += BodyID.comets.map { perihelion(of: $0, after: start) }
        return all.compactMap { $0 }.sorted { $0.time < $1.time }
    }

    /// The next time one body's shadow falls on another.
    public static func eclipse(on id: BodyID, by other: BodyID, after start: SimulationTime) -> SkyEvent? {
        let moon = Catalog.body(id).kind == .moon ? id : other, period = Catalog.body(moon).periodDays * Astro.day
        func look(_ t: Double) -> Eclipse.Alignment {
            let time = SimulationTime(seconds: t)
            return Eclipse.alignment(of: other, on: id, occluderAt: Ephemeris.state(of: other, at: time).position, bodyAt: Ephemeris.state(of: id, at: time).position)
        }
        func miss(_ t: Double) -> Double { let a = look(t); return a.isSunward ? a.miss : 1e12 }
        guard let t = firstLow(miss, from: start.seconds, step: period / 48, span: max(3 * 365.25 * Astro.day, period * 60), below: { look($0).isEclipse && ($0 > start.seconds) }) else { return nil }
        let a = look(t), time = SimulationTime(seconds: t), name = Catalog.body(id).name, by = Catalog.body(other).name
        if id == .moon {
            let how = a.isTotal ? "Total" : a.region == .umbra ? "Partial" : "Penumbral"
            return SkyEvent(kind: .lunarEclipse, body: id, other: other, time: time, title: "Lunar eclipse", detail: "\(how). The Earth's shadow crosses the Moon.")
        }
        if id == .earth {
            let how = a.region == .umbra ? "Total" : a.region == .antumbra ? "Annular" : "Partial"
            return SkyEvent(kind: .solarEclipse, body: id, other: other, time: time, title: "Solar eclipse", detail: "\(how). The Moon's shadow crosses the Earth.")
        }
        return SkyEvent(kind: .shadowTransit, body: id, other: other, time: time, title: "\(by) shadow transit", detail: "\(by)'s shadow crosses \(name).")
    }

    /// The first solar eclipse whose shadow axis passes well inside the Earth's disc.
    public static func centralSolarEclipse(after start: SimulationTime) -> SimulationTime {
        var t = start
        for _ in 0..<12 {
            guard let e = eclipse(on: .earth, by: .moon, after: t) else { break }
            let sky = EphemerisSnapshot(time: e.time)
            if Eclipse.alignment(of: .moon, on: .earth, occluderAt: sky[.moon].position, bodyAt: sky[.earth].position).miss < 3200 { return e.time }
            t = e.time + 20 * Astro.day
        }
        return t
    }

    /// The next time an inner planet crosses the Sun's face as seen from the Earth.
    public static func transit(of id: BodyID, after start: SimulationTime) -> SkyEvent? {
        let sun = Catalog.body(.sol).radius
        func gap(_ t: Double) -> Double {
            let time = SimulationTime(seconds: t), e = Ephemeris.state(of: .earth, at: time).position, p = Ephemeris.state(of: id, at: time).position - e
            return p.length > e.length ? 10 : atan2(p.cross(-e).length, p.dot(-e))
        }
        func crosses(_ t: Double) -> Bool { gap(t) < asin(sun / Ephemeris.state(of: .earth, at: SimulationTime(seconds: t)).position.length) }
        guard let t = firstLow(gap, from: start.seconds, step: 3 * Astro.day, span: 260 * 365.25 * Astro.day, below: { crosses($0) && $0 > start.seconds }) else { return nil }
        let name = Catalog.body(id).name
        return SkyEvent(kind: .transit, body: .sol, other: id, time: SimulationTime(seconds: t), title: "Transit of \(name)", detail: "\(name) crosses the Sun, seen from the Earth.")
    }

    /// The next time an outer planet stands opposite the Sun in the Earth's sky.
    public static func opposition(of id: BodyID, after start: SimulationTime) -> SkyEvent? {
        func fromOpposite(_ t: Double) -> Double {
            let time = SimulationTime(seconds: t), e = Ephemeris.state(of: .earth, at: time).position, p = Ephemeris.state(of: id, at: time).position - e
            // Measured along the ecliptic, as almanacs do.
            return abs(remainder(atan2(p.y, p.x) - atan2(e.y, e.x), 2 * .pi))
        }
        guard let t = firstLow(fromOpposite, from: start.seconds, step: 4 * Astro.day, span: 3 * 365.25 * Astro.day, below: { fromOpposite($0) < 0.01 && $0 > start.seconds }) else { return nil }
        let time = SimulationTime(seconds: t), range = (Ephemeris.state(of: id, at: time).position - Ephemeris.state(of: .earth, at: time).position).length
        return SkyEvent(kind: .opposition, body: id, other: .earth, time: time, title: "\(Catalog.body(id).name) opposition", detail: "Opposite the Sun and \(Readout.distance(range)) from the Earth.")
    }

    public static func perihelion(of id: BodyID, after start: SimulationTime) -> SkyEvent? {
        let b = Catalog.body(id)
        guard case .small(let s) = b.orbit else { return nil }
        let passage = SimulationTime(julianDate: s.epoch - s.meanAnomaly / 360 * s.period).seconds, period = s.period * Astro.day
        let t = passage + ((start.seconds - passage) / period).rounded(.down) * period + period
        return SkyEvent(kind: .perihelion, body: id, other: nil, time: SimulationTime(seconds: t), title: "\(b.name) perihelion", detail: "Closest to the Sun, at \(Readout.distance(b.semiMajorAxis * (1 - b.eccentricity))).")
    }

    /// Steps along until a value stops falling, narrows the low point down, and returns the first that passes the check.
    private static func firstLow(_ f: (Double) -> Double, from start: Double, step: Double, span: Double, below check: (Double) -> Bool) -> Double? {
        var a = f(start - step), b = f(start), t = start
        while t < start + span {
            let c = f(t + step)
            if b <= a, b < c {
                var lo = t - step, hi = t + step
                let k = (5.0.squareRoot() - 1) / 2
                for _ in 0..<60 { let x = hi - k * (hi - lo), y = lo + k * (hi - lo); if f(x) < f(y) { hi = y } else { lo = x }; if hi - lo < 0.5 { break } }
                let low = (lo + hi) / 2
                if check(low) { return low }
            }
            a = b; b = c; t += step
        }
        return nil
    }
}
