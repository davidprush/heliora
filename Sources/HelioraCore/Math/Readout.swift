import Foundation

/// Compact number formats shared by the HUD, the labels and the planner.
public enum Readout {
    public static func distance(_ km: Double) -> String {
        guard km.isFinite else { return "∞" }
        let a = abs(km)
        if a >= 0.1 * Astro.au { return String(format: "%.3f AU", km / Astro.au) }
        if a >= 1e6 { return String(format: "%.2f M km", km / 1e6) }
        if a >= 1000 { return grouped(km) + " km" }
        if a >= 10 { return String(format: "%.0f km", km) }
        return a >= 1 ? String(format: "%.1f km", km) : String(format: "%.0f m", km * 1000)
    }
    public static func speed(_ kms: Double) -> String {
        guard kms.isFinite else { return "∞" }
        let a = abs(kms)
        if a < 0.0005 { return "0 m/s" }
        if a >= 1000 { return grouped(kms) + " km/s" }
        if a >= 100 { return String(format: "%.1f km/s", kms) }
        return a >= 1 ? String(format: "%.2f km/s", kms) : String(format: "%.0f m/s", kms * 1000)
    }
    public static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "∞" }
        // The clock adds up in small parts, so a full day may be a millionth of a second short.
        let s = abs(seconds) >= 60 ? abs(seconds).rounded() : abs(seconds), sign = seconds < 0 ? "-" : ""
        if s >= 2 * 365.25 * 86400 { return sign + String(format: "%.1f y", s / 365.25 / 86400) }
        if s >= 86400 { return sign + String(format: "%d d %02d h", Int(s / 86400), Int(s / 3600) % 24) }
        if s >= 3600 { return sign + String(format: "%d h %02d m", Int(s / 3600), Int(s / 60) % 60) }
        return s >= 60 ? sign + String(format: "%d m %02d s", Int(s / 60), Int(s) % 60) : sign + String(format: "%.0f s", s)
    }
    /// One-way light time with tenths of a second, such as 8m 19.0s.
    public static func lightTime(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "∞" }
        if seconds < 0.1 { return seconds < 1e-3 ? String(format: "%.1f µs", seconds * 1e6) : String(format: "%.1f ms", seconds * 1e3) }
        let tenths = (seconds * 10).rounded(), h = Int(tenths / 36_000), m = Int(tenths / 600) % 60, s = tenths.truncatingRemainder(dividingBy: 600) / 10
        if h > 0 { return String(format: "%dh %02dm %04.1fs", h, m, s) }
        return m > 0 ? String(format: "%dm %04.1fs", m, s) : String(format: "%.1fs", s)
    }
    /// An angle in the sky, in arcseconds, or in degrees and arcminutes when it is wide.
    public static func arc(_ arcseconds: Double) -> String {
        guard arcseconds.isFinite else { return "—" }
        if arcseconds >= 36_000 { return String(format: "%.1f°", arcseconds / 3600) }
        if arcseconds >= 1000 { return grouped(arcseconds) + "″" }
        return String(format: arcseconds >= 100 ? "%.0f″" : arcseconds >= 10 ? "%.1f″" : arcseconds >= 0.01 ? "%.2f″" : "%.4f″", arcseconds)
    }
    public static func phase(_ radians: Double?) -> String { radians.map { String(format: "%.1f°", $0.degrees) } ?? "—" }
    /// A day such as 12 Mar 2550.
    public static func date(_ t: SimulationTime) -> String { t.label.components(separatedBy: " · ")[0] }
    public static func warp(_ w: Double) -> String { grouped(w.rounded()) + "×" }
    /// One for each number of digits. They are slow to make and are never changed afterwards, so any thread may use them.
    private static let formatters: [NumberFormatter] = (0...6).map { digits in
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = digits; f.minimumFractionDigits = digits
        return f
    }
    public static func grouped(_ v: Double, digits: Int = 0) -> String {
        let f = formatters[min(max(digits, 0), formatters.count - 1)]
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}
