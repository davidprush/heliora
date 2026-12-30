import Foundation

/// Curated one-click Demo Director showcase presets with narration cards and instant reset.
public enum DemoDirectorPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case saturnRingSkim
    case europaPlumeRover
    case zeroGStationDocking
    case marsAerocaptureDescent
    case jovianSystem

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .saturnRingSkim: return "Saturn Ring Skim"
        case .europaPlumeRover: return "Europa Plume Rover"
        case .zeroGStationDocking: return "Zero-G Station Docking"
        case .marsAerocaptureDescent: return "Mars Aerocapture"
        case .jovianSystem: return "Jovian System"
        }
    }

    public var badge: String {
        switch self {
        case .saturnRingSkim: return "Metal Rings · Cassini"
        case .europaPlumeRover: return "MLX Path · Cryo-Plumes"
        case .zeroGStationDocking: return "6-DOF EVA · PBR Station"
        case .marsAerocaptureDescent: return "Plasma Sheath · TPS"
        case .jovianSystem: return "GRS · Aurora · Io Torus"
        }
    }

    public var narrationHeadline: String {
        switch self {
        case .saturnRingSkim:
            return "Skimming Saturn's B-Ring Ice Stream"
        case .europaPlumeRover:
            return "Conamara Chaos Cryo-Plume Expedition"
        case .zeroGStationDocking:
            return "Meridian Dock Zero-G Assembly & EVA"
        case .marsAerocaptureDescent:
            return "Hypersonic Mars Aerocapture to Jezero"
        case .jovianSystem:
            return "Jupiter's Bands, Polar Auroras & Io Torus"
        }
    }

    public var narrationBody: String {
        switch self {
        case .saturnRingSkim:
            return "Volumetric ring optical depth, instanced ice particles, Cassini shadow bands, and full Newtonian flight telemetry running natively on Apple Silicon."
        case .europaPlumeRover:
            return "Low-gravity 6-wheel rover traverse across fractured water-ice ridges beneath backlit south-polar cryo-vents with MLX GPU slope-aware pathfinding."
        case .zeroGStationDocking:
            return "Sunlit modular orbital station with PBR solar wings, active docking bay beacons, cold-gas RCS puffs, and tethered 6-DOF EVA inspection."
        case .marsAerocaptureDescent:
            return "Unbroken orbit-to-surface corridor with live Sutton-Graves stagnation heating, ionized bow shock plasma sheath, and Jezero Ridge guidance."
        case .jovianSystem:
            return "9.925-hour zonal belts, anticyclonic Great Red Spot, UV-tinted polar aurora ovals, 9.6° tilted Io plasma torus, and real-time Galilean shadow transits."
        }
    }

    public var highlights: [String] {
        switch self {
        case .saturnRingSkim: return ["B-Ring Ice Field", "Fresnel Haze", "60 FPS Metal"]
        case .europaPlumeRover: return ["1.32 m/s² Gravity", "MLX A* Route", "Cryo-Vents"]
        case .zeroGStationDocking: return ["Modular PBR", "Tether Physics", "RCS Plumes"]
        case .marsAerocaptureDescent: return ["Mach 17.6 Entry", "TPS Ablator", "Unbroken Flight"]
        case .jovianSystem: return ["1:2:4 Resonance", "9.6° Plasma Torus", "Shadow Transits"]
        }
    }
}

/// Deterministic state for the one-click Demo Director with instant reset support.
public struct DemoDirectorState: Equatable, Sendable {
    public var isActive: Bool = false
    public var activePreset: DemoDirectorPreset = .saturnRingSkim
    public var resetCount: Int = 0

    public init() {}

    public mutating func activate(_ preset: DemoDirectorPreset) {
        activePreset = preset
        isActive = true
    }

    public mutating func resetCurrent() {
        guard isActive else { return }
        resetCount += 1
    }

    public mutating func stop() {
        isActive = false
    }
}
