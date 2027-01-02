import AppKit
import Foundation
import HelioraCore
import Metal

/// Queries Metal device capabilities and resolves display-aware frame pacing (30 / 60 / 120 Hz + Automatic).
public enum DisplayPacing {
    public static func detectCapabilities(device: MTLDevice) -> GPUCapabilities {
        let apple7 = device.supportsFamily(.apple7)
        let apple8 = device.supportsFamily(.apple8)
        let apple9 = device.supportsFamily(.apple9)
        var apple10 = false
        var metal4 = false
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            apple10 = device.supportsFamily(.apple10)
            metal4 = device.supportsFamily(.metal4)
        }
        #endif
        return GPUCapabilities(
            gpuName: device.name,
            hasApple7: apple7,
            hasApple8: apple8,
            hasApple9: apple9,
            hasApple10: apple10,
            hasMetal4: metal4,
            recommendedMaxWorkingSetBytes: device.recommendedMaxWorkingSetSize
        )
    }

    /// Reads the maximum refresh rate of the screen hosting the given window (defaults to 60 Hz).
    public static func displayMaxHz(for window: NSWindow?) -> Int {
        let screen = window?.screen ?? NSScreen.main
        let hz = screen?.maximumFramesPerSecond ?? 60
        return max(30, hz)
    }

    /// Pure function resolving effective target FPS from user preference, display capability, hardware, and power state.
    public static func resolveTargetFPS(
        mode: FrameCapMode,
        displayMaxHz: Int,
        isM5OrNewer: Bool,
        lowPowerMode: Bool = false,
        isOccluded: Bool = false,
        steppedDownFrom120: Bool = false
    ) -> Int {
        if isOccluded { return 15 }
        let safeMax = max(30, displayMaxHz)
        var wanted: Int
        switch mode {
        case .fps30:
            wanted = 30
        case .fps60:
            wanted = min(60, safeMax)
        case .fps120:
            wanted = safeMax >= 120 ? 120 : min(60, safeMax)
        case .automatic:
            if isM5OrNewer && safeMax >= 120 && !steppedDownFrom120 {
                wanted = 120
            } else {
                wanted = min(60, safeMax)
            }
        }
        if steppedDownFrom120 && wanted > 60 { wanted = 60 }
        if lowPowerMode { wanted = min(wanted, 60) }
        return max(30, wanted)
    }
}
