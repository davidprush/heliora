import Foundation

/// Curated one-click cinematic presets for the Showcase / Grand Tour Director mode.
/// Strictly space-sim-first — zero combat or Staging200 content.
public enum ShowcasePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case grandTour
    case saturnRingEclipse
    case earthReentryAurora
    case jupiterIoShadow
    case orbitalStationDocking
    case marsSurfaceRover

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .grandTour: "2549 Grand Tour"
        case .saturnRingEclipse: "Saturn Ring Eclipse"
        case .earthReentryAurora: "Earth Re-entry & Aurora"
        case .jupiterIoShadow: "Jupiter–Io Shadow Transit"
        case .orbitalStationDocking: "Orbital Station Docking"
        case .marsSurfaceRover: "Mars Surface Rover"
        }
    }

    /// Concise single-line caption displayed on the blurred-glass Showcase card.
    public var caption: String {
        switch self {
        case .grandTour: "Automated flyby across the 2549 Solar System — press any control for instant takeover."
        case .saturnRingEclipse: "Saturn's umbra and penumbra sweeping across the ice rings with adaptive starlight."
        case .earthReentryAurora: "ISV Meridian atmospheric entry plasma sheath over polar auroras and city lights."
        case .jupiterIoShadow: "Io transiting Jupiter's shadow cone with active volcanic plumes and eclipse dimming."
        case .orbitalStationDocking: "Precision 6-DOF approach to Meridian Orbital Dock amid rotating habitat rings and traffic."
        case .marsSurfaceRover: "Landed ISV Meridian with articulated 6-wheel rover, terrain tilt, dust plume and science beacon."
        }
    }

    public var symbol: String {
        switch self {
        case .grandTour: "sparkles"
        case .saturnRingEclipse: "circle.lefthalf.filled"
        case .earthReentryAurora: "flame.fill"
        case .jupiterIoShadow: "moonphase.waning.crescent"
        case .orbitalStationDocking: "dot.scope"
        case .marsSurfaceRover: "car.fill"
        }
    }
}
