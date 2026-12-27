import Foundation

/// Curated one-click Showcase / Grand Tour Director presets for Heliora 1.11.0.
public enum ShowcasePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case cometDualTail
    case enceladusPlumes
    case dockingAlignment
    case titanRoverOutpost
    case mlxSpectralAerobrake
    case saturnEclipseCME

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cometDualTail: "Comet Dual-Tail"
        case .enceladusPlumes: "Enceladus Plumes"
        case .dockingAlignment: "Docking Cam"
        case .titanRoverOutpost: "Titan Rover Shore"
        case .mlxSpectralAerobrake: "MLX Spectral"
        case .saturnEclipseCME: "Saturn Eclipse"
        }
    }

    /// Concise caption displayed on the blurred-glass Showcase card.
    public var caption: String {
        switch self {
        case .cometDualTail: "Comet C/2549 Heliora close flyby with anti-solar cyan ion tail, curved golden dust tail and coma."
        case .enceladusPlumes: "Backlit south-polar cryovolcanic ice jets erupting from Enceladus above Saturn's rings."
        case .dockingAlignment: "Precision 6-DOF Docking Alignment Cam on Meridian Orbital Dock with live 3D Navball."
        case .titanRoverOutpost: "Articulated 6-wheel rover on Titan's hazy Kraken Mare hydrocarbon shore with core drill & beacon."
        case .mlxSpectralAerobrake: "Live MLX GPU 64-band spectral scanner, aerobraking corridor solver and Metal telemetry."
        case .saturnEclipseCME: "Saturn's dark umbra cutting across its ice rings under active solar CME storm conditions."
        }
    }

    public var symbol: String {
        switch self {
        case .cometDualTail: "sparkles"
        case .enceladusPlumes: "wind"
        case .dockingAlignment: "dot.scope"
        case .titanRoverOutpost: "car.fill"
        case .mlxSpectralAerobrake: "waveform.path.ecg"
        case .saturnEclipseCME: "circle.lefthalf.filled"
        }
    }
}
