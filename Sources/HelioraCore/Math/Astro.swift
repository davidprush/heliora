import Foundation

public enum Astro {
    public static let au = 149_597_870.7
    public static let lightYear = 9.460_730_472_580_8e12
    public static let sunMu = 1.327_124_400_18e11
    public static let day = 86_400.0
    public static let julianCentury = 36_525.0
    public static let j2000 = 2_451_545.0
    public static let standardGravity = 9.806_65e-3
    public static let stefanBoltzmann = 5.670_374e-8
}

/// A moment on the simulation clock, stored as seconds after J2000 so that a double keeps microsecond steps in 2549.
public struct SimulationTime: Codable, Hashable, Comparable, Sendable {
    public var seconds: Double
    public init(seconds: Double) { self.seconds = seconds }
    public init(julianDate: Double) { seconds = (julianDate - Astro.j2000) * Astro.day }

    /// Gregorian calendar date, using the Fliegel and Van Flandern day number.
    public init(year: Int, month: Int, day: Int, hour: Double = 0) {
        let a = (14 - month) / 12, y = year + 4800 - a, m = month + 12 * a - 3
        let number = day + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        self.init(julianDate: Double(number) - 0.5 + hour / 24)
    }

    /// The start of the simulation: 12 June 2549.
    public static let campaignStart = SimulationTime(year: 2549, month: 6, day: 12, hour: 14)

    public var julianDate: Double { Astro.j2000 + seconds / Astro.day }
    public var centuries: Double { seconds / Astro.day / Astro.julianCentury }

    public var calendar: (year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
        let shifted = seconds + 43_200
        let dayIndex = (shifted / Astro.day).rounded(.down)
        let rest = Int(shifted - dayIndex * Astro.day)
        let a = Int(dayIndex) + 2_451_545 + 32044
        let b = (4 * a + 3) / 146_097, c = a - 146_097 * b / 4
        let d = (4 * c + 3) / 1461, e = c - 1461 * d / 4, m = (5 * e + 2) / 153
        return (100 * b + d - 4800 + m / 10, m + 3 - 12 * (m / 10), e - (153 * m + 2) / 5 + 1, rest / 3600, rest / 60 % 60, rest % 60)
    }

    public var label: String {
        let c = calendar
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return String(format: "%d %@ %d · %02d:%02d:%02d", c.day, months[c.month - 1], c.year, c.hour, c.minute, c.second)
    }

    public static func < (a: SimulationTime, b: SimulationTime) -> Bool { a.seconds < b.seconds }
    public static func + (a: SimulationTime, s: Double) -> SimulationTime { SimulationTime(seconds: a.seconds + s) }
    public static func - (a: SimulationTime, b: SimulationTime) -> Double { a.seconds - b.seconds }
}
