import Foundation

/// A point where a small ship keeps its place between two bodies. Worked out with the circular restricted three-body model.
public enum LagrangeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case earthSunL1, earthSunL2, earthSunL3, earthSunL4, earthSunL5
    case earthMoonL4, earthMoonL5
    public var id: String { rawValue }
    public var primary: BodyID { isLunar ? .earth : .sol }
    public var secondary: BodyID { isLunar ? .moon : .earth }
    public var isLunar: Bool { self == .earthMoonL4 || self == .earthMoonL5 }
    public var number: Int { Int(String(rawValue.last!))! }
    public var name: String { (isLunar ? "Earth–Moon L" : "Earth–Sun L") + "\(number)" }
    public var shortName: String { "L\(number)" }
    public var note: String {
        switch self {
        case .earthSunL1: "Between the Earth and the Sun, with an unbroken view of both. Solar observatories stay near it."
        case .earthSunL2: "Behind the Earth, with the Sun, Earth and Moon all on one side. Good for cold telescopes."
        case .earthSunL3: "On the far side of the Sun, never seen from the Earth."
        case .earthSunL4: "Sixty degrees ahead of the Earth. Stable, and home to a few small asteroids."
        case .earthSunL5: "Sixty degrees behind the Earth. Stable, with an early view of solar storms."
        case .earthMoonL4: "Sixty degrees ahead of the Moon, on the Moon's own orbit."
        case .earthMoonL5: "Sixty degrees behind the Moon, on the Moon's own orbit."
        }
    }
    public var isStable: Bool { number > 3 }
}

public enum LagrangePoints {
    /// Mass of the smaller body as a share of both. The Earth and Moon pull on the Sun's points together.
    public static func massShare(_ id: LagrangeID) -> Double {
        let small = id.isLunar ? Catalog.body(.moon).mu : Catalog.body(.earth).mu + Catalog.body(.moon).mu, large = Catalog.body(id.primary).mu
        return small / (small + large)
    }

    /// Place in units of the distance between the bodies, measured from the larger one: along the line to the smaller one, and ahead of it.
    public static func place(number: Int, massShare m: Double) -> (along: Double, ahead: Double) {
        switch number {
        case 4: return (0.5, 3.0.squareRoot() / 2)
        case 5: return (0.5, -3.0.squareRoot() / 2)
        default:
            // Pull of both bodies against the turning frame. It rises steadily between the bodies, so halving always finds the balance.
            func balance(_ x: Double) -> Double { let a = x + m, b = x - 1 + m; return x - (1 - m) * a / pow(abs(a), 3) - m * b / pow(abs(b), 3) }
            var (lo, hi) = number == 1 ? (-m + 1e-9, 1 - m - 1e-9) : number == 2 ? (1 - m + 1e-9, 2.0) : (-2.0, -m - 1e-9)
            for _ in 0..<80 { let mid = (lo + hi) / 2; if balance(mid) < 0 { lo = mid } else { hi = mid } }
            return ((lo + hi) / 2 + m, 0)
        }
    }
    private static let places: [LagrangeID: (along: Double, ahead: Double)] = Dictionary(uniqueKeysWithValues: LagrangeID.allCases.map { ($0, place(number: $0.number, massShare: massShare($0))) })

    /// Heliocentric state. It follows the bodies as they are now, so the point breathes with their real distance.
    public static func state(of id: LagrangeID, in sky: EphemerisSnapshot) -> StateVector {
        let base = sky[id.primary], arm = sky[id.secondary] - base, (along, ahead) = places[id]!
        let axis = arm.position.cross(arm.velocity).normalizedOrZero
        return StateVector(position: base.position + arm.position * along + axis.cross(arm.position) * ahead, velocity: base.velocity + arm.velocity * along + axis.cross(arm.velocity) * ahead)
    }
}
