import Darwin
import Foundation
import simd

/// Jovian system physics, Galilean 1:2:4 Laplace resonance, Io plasma torus geometry,
/// and chronological transit/shadow-transit/eclipse/occultation event forecasting.
public enum JovianSystem {
    /// The four Galilean moons in orbital order from Jupiter.
    public static let galileanMoons: [BodyID] = [.io, .europa, .ganymede, .callisto]

    /// Real Jupiter sidereal rotation period derived from Catalog spin rate (~9.925 hours).
    public static var jupiterRotationPeriodHours: Double {
        360.0 / abs(Catalog.body(.jupiter).spin) * 24.0
    }

    /// Jupiter magnetic dipole tilt relative to its rotational axis (degrees).
    public static let ioTorusTiltDegrees: Double = 9.6
    /// Magnetic pole longitude in Jupiter's body-fixed frame (degrees).
    public static let ioTorusMagneticLongitudeDegrees: Double = -159.0
    /// Io plasma torus radial extent and vertical half-thickness in Jupiter radii (R_J).
    public static let ioTorusInnerRadii: Double = 4.90
    public static let ioTorusPeakRadii: Double = 5.90
    public static let ioTorusOuterRadii: Double = 7.60
    public static let ioTorusHalfHeightRadii: Double = 0.72

    /// Returns the unit magnetic dipole axis of Jupiter in world coordinates (tilted 9.6° from the spin pole).
    public static func ioTorusAxis(orientation q: simd_quatd) -> Vec3 {
        let tilt = ioTorusTiltDegrees.radians
        let lon = ioTorusMagneticLongitudeDegrees.radians
        let localAxis = Vec3(sin(tilt) * cos(lon), sin(tilt) * sin(lon), cos(tilt))
        return q.act(localAxis).normalizedOrZero
    }

    /// Physical snapshot of the Galilean 1:2:4 Laplace orbital resonance at a given epoch.
    public struct LaplaceResonance: Equatable, Sendable {
        public var ioPeriodDays: Double
        public var europaPeriodDays: Double
        public var ganymedePeriodDays: Double
        public var callistoPeriodDays: Double
        public var europaToIoRatio: Double
        public var ganymedeToEuropaRatio: Double
        public var ganymedeToIoRatio: Double
        /// n_Io - 3*n_Europa + 2*n_Ganymede in degrees/day (near 0 for exact Laplace resonance).
        public var meanMotionRelationDegPerDay: Double
        /// Instantaneous Laplace phase angle (lambda_Io - 3*lambda_Europa + 2*lambda_Ganymede) wrapped to [0, 360).
        public var laplaceAngleDeg: Double
    }

    public static func laplaceResonance(at time: SimulationTime) -> LaplaceResonance {
        let io = Catalog.body(.io)
        let eu = Catalog.body(.europa)
        let ga = Catalog.body(.ganymede)
        let ca = Catalog.body(.callisto)

        let pIo = io.periodDays
        let pEu = eu.periodDays
        let pGa = ga.periodDays
        let pCa = ca.periodDays

        let nIo = 360.0 / pIo
        let nEu = 360.0 / pEu
        let nGa = 360.0 / pGa
        let relation = nIo - 3.0 * nEu + 2.0 * nGa

        // Compute orbital longitudes around Jupiter in Jupiter's equatorial frame.
        let sky = EphemerisSnapshot(time: time)
        let jPos = sky[.jupiter].position
        let qInv = Catalog.body(.jupiter).orientation(at: time).inverse
        func longitudeDeg(_ id: BodyID) -> Double {
            let rel = qInv.act(sky[id].position - jPos)
            var deg = atan2(rel.y, rel.x).degrees
            if deg < 0 { deg += 360.0 }
            return deg
        }
        let lIo = longitudeDeg(.io)
        let lEu = longitudeDeg(.europa)
        let lGa = longitudeDeg(.ganymede)
        var phi = (lIo - 3.0 * lEu + 2.0 * lGa).truncatingRemainder(dividingBy: 360.0)
        if phi < 0 { phi += 360.0 }

        return LaplaceResonance(
            ioPeriodDays: pIo,
            europaPeriodDays: pEu,
            ganymedePeriodDays: pGa,
            callistoPeriodDays: pCa,
            europaToIoRatio: pEu / pIo,
            ganymedeToEuropaRatio: pGa / pEu,
            ganymedeToIoRatio: pGa / pIo,
            meanMotionRelationDegPerDay: relation,
            laplaceAngleDeg: phi
        )
    }

    /// A real Galilean moon phenomenon computed directly from solar-system ephemeris geometry.
    public struct JovianEvent: Identifiable, Hashable, Sendable {
        public enum Kind: String, CaseIterable, Codable, Sendable {
            case shadowTransit
            case transit
            case eclipse
            case occultation

            public var label: String {
                switch self {
                case .shadowTransit: return "Shadow Transit"
                case .transit: return "Disk Transit"
                case .eclipse: return "Jupiter Eclipse"
                case .occultation: return "Occultation"
                }
            }

            public var shortTag: String {
                switch self {
                case .shadowTransit: return "SHD"
                case .transit: return "TRN"
                case .eclipse: return "ECL"
                case .occultation: return "OCC"
                }
            }
        }

        public var kind: Kind
        public var moon: BodyID
        public var time: SimulationTime
        public var durationMinutes: Double
        public var title: String
        public var detail: String

        public var id: String {
            "\(kind.rawValue)-\(moon.rawValue)-\(Int(time.seconds.rounded()))"
        }
    }

    /// Computes upcoming Jovian phenomena (shadow transits, disk transits, eclipses, and occultations)
    /// across the Galilean moons, strictly ordered chronologically.
    public static func upcomingEvents(after start: SimulationTime, limit: Int = 12, spanDays: Double = 18.0) -> [JovianEvent] {
        let jupiterRadius = Catalog.body(.jupiter).radius
        let spanSec = max(1.0, spanDays) * Astro.day
        let endSec = start.seconds + spanSec
        var found: [JovianEvent] = []

        for moon in galileanMoons {
            let body = Catalog.body(moon)
            let periodSec = body.periodDays * Astro.day
            let step = max(900.0, min(periodSec / 72.0, 3600.0))
            let orbitalSpeedKmS = 2.0 * .pi * body.semiMajorAxis / periodSec

            // Helper to scan a scalar miss function for local minima below threshold.
            func scanMinima(
                kind: JovianEvent.Kind,
                miss: (Double) -> Double,
                predicate: (Double) -> Bool
            ) {
                var t = start.seconds + step
                var prev = miss(start.seconds)
                var curr = miss(t)
                var lastAdded: Double = -.infinity
                while t < endSec {
                    let nextT = min(t + step, endSec)
                    let nextVal = miss(nextT)
                    if curr <= prev && curr <= nextVal && curr < jupiterRadius * 1.5 {
                        // Golden-section refine within [t - step, nextT].
                        var lo = max(start.seconds, t - step)
                        var hi = nextT
                        for _ in 0..<18 {
                            let m1 = lo + (hi - lo) * 0.381966
                            let m2 = hi - (hi - lo) * 0.381966
                            if miss(m1) < miss(m2) { hi = m2 } else { lo = m1 }
                        }
                        let bestT = 0.5 * (lo + hi)
                        if bestT > start.seconds + 60.0, bestT - lastAdded > periodSec * 0.4, predicate(bestT) {
                            let b = min(0.96, miss(bestT) / jupiterRadius)
                            let chordKm = 2.0 * jupiterRadius * sqrt(max(0.05, 1.0 - b * b))
                            let durMin = max(12.0, (chordKm / max(orbitalSpeedKmS, 1.0)) / 60.0)
                            let mName = body.name
                            let (title, detail): (String, String)
                            switch kind {
                            case .shadowTransit:
                                title = "\(mName) Shadow Transit"
                                detail = "\(mName)'s umbra crosses Jupiter's cloud tops."
                            case .transit:
                                title = "\(mName) Disk Transit"
                                detail = "\(mName) passes across Jupiter's sunlit face."
                            case .eclipse:
                                title = "\(mName) Eclipse"
                                detail = "\(mName) enters Jupiter's umbral shadow cone."
                            case .occultation:
                                title = "\(mName) Occultation"
                                detail = "\(mName) passes behind Jupiter's limb from Earth."
                            }
                            found.append(JovianEvent(
                                kind: kind,
                                moon: moon,
                                time: SimulationTime(seconds: bestT),
                                durationMinutes: durMin,
                                title: title,
                                detail: detail
                            ))
                            lastAdded = bestT
                        }
                    }
                    prev = curr
                    curr = nextVal
                    t = nextT
                }
            }

            // 1. Shadow transit on Jupiter's disk (moon between Sun and Jupiter)
            scanMinima(
                kind: .shadowTransit,
                miss: { t in
                    let time = SimulationTime(seconds: t)
                    let a = Eclipse.alignment(of: moon, on: .jupiter, occluderAt: Ephemeris.state(of: moon, at: time).position, bodyAt: Ephemeris.state(of: .jupiter, at: time).position)
                    return a.isSunward ? a.miss : 1e12
                },
                predicate: { t in
                    let time = SimulationTime(seconds: t)
                    let a = Eclipse.alignment(of: moon, on: .jupiter, occluderAt: Ephemeris.state(of: moon, at: time).position, bodyAt: Ephemeris.state(of: .jupiter, at: time).position)
                    return a.isEclipse && a.miss < jupiterRadius * 0.98
                }
            )

            // 2. Moon eclipse in Jupiter's shadow (Jupiter between Sun and moon)
            scanMinima(
                kind: .eclipse,
                miss: { t in
                    let time = SimulationTime(seconds: t)
                    let a = Eclipse.alignment(of: .jupiter, on: moon, occluderAt: Ephemeris.state(of: .jupiter, at: time).position, bodyAt: Ephemeris.state(of: moon, at: time).position)
                    return a.isSunward ? a.miss : 1e12
                },
                predicate: { t in
                    let time = SimulationTime(seconds: t)
                    let a = Eclipse.alignment(of: .jupiter, on: moon, occluderAt: Ephemeris.state(of: .jupiter, at: time).position, bodyAt: Ephemeris.state(of: moon, at: time).position)
                    return a.isEclipse
                }
            )

            // 3. Earth-line-of-sight disk transit (moon in front of Jupiter)
            scanMinima(
                kind: .transit,
                miss: { t in
                    let time = SimulationTime(seconds: t)
                    let earth = Ephemeris.state(of: .earth, at: time).position
                    let jup = Ephemeris.state(of: .jupiter, at: time).position - earth
                    let m = Ephemeris.state(of: moon, at: time).position - earth
                    let jDist = jup.length
                    guard jDist > 0 else { return 1e12 }
                    let dir = jup / jDist
                    let along = m.dot(dir)
                    guard along < jDist else { return 1e12 }
                    return (m - dir * along).length
                },
                predicate: { t in
                    let time = SimulationTime(seconds: t)
                    let earth = Ephemeris.state(of: .earth, at: time).position
                    let jup = Ephemeris.state(of: .jupiter, at: time).position - earth
                    let m = Ephemeris.state(of: moon, at: time).position - earth
                    let jDist = jup.length
                    guard jDist > 0 else { return false }
                    let dir = jup / jDist
                    let along = m.dot(dir)
                    let perp = (m - dir * along).length
                    return along < jDist && perp < jupiterRadius * 0.98
                }
            )

            // 4. Earth-line-of-sight occultation (moon behind Jupiter)
            scanMinima(
                kind: .occultation,
                miss: { t in
                    let time = SimulationTime(seconds: t)
                    let earth = Ephemeris.state(of: .earth, at: time).position
                    let jup = Ephemeris.state(of: .jupiter, at: time).position - earth
                    let m = Ephemeris.state(of: moon, at: time).position - earth
                    let jDist = jup.length
                    guard jDist > 0 else { return 1e12 }
                    let dir = jup / jDist
                    let along = m.dot(dir)
                    guard along > jDist else { return 1e12 }
                    return (m - dir * along).length
                },
                predicate: { t in
                    let time = SimulationTime(seconds: t)
                    let earth = Ephemeris.state(of: .earth, at: time).position
                    let jup = Ephemeris.state(of: .jupiter, at: time).position - earth
                    let m = Ephemeris.state(of: moon, at: time).position - earth
                    let jDist = jup.length
                    guard jDist > 0 else { return false }
                    let dir = jup / jDist
                    let along = m.dot(dir)
                    let perp = (m - dir * along).length
                    return along > jDist && perp < jupiterRadius * 0.98
                }
            )
        }

        return Array(found.sorted { $0.time < $1.time }.prefix(limit))
    }

    /// Finds the next shadow transit of a Galilean moon across Jupiter's disk.
    public static func nextShadowTransit(moon: BodyID = .io, after start: SimulationTime) -> JovianEvent? {
        let events = upcomingEvents(after: start, limit: 32, spanDays: 20.0)
        return events.first { $0.kind == .shadowTransit && $0.moon == moon }
            ?? events.first { $0.kind == .shadowTransit }
    }
}

/// Standing Apple Silicon M1 performance budgets and real process memory measurement.
public enum PerformanceBudget {
    public static let targetFPS: Double = 60.0
    public static let maxFrameP95Ms: Double = 16.7
    public static let maxAppRAMBytes: UInt64 = 3 * 1024 * 1024 * 1024
    public static let maxTerrainCacheBytes: UInt64 = 768 * 1024 * 1024

    /// Returns real current process physical memory footprint in bytes via Mach task_vm_info.
    public static func processFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
