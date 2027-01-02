import Foundation

/// Detected GPU capability flags passed from HelioraMetal so HelioraCore stays Metal-free and unit-testable.
public struct GPUCapabilities: Equatable, Hashable, Codable, Sendable {
    public var gpuName: String
    public var hasApple7: Bool
    public var hasApple8: Bool
    public var hasApple9: Bool
    public var hasApple10: Bool
    public var hasMetal4: Bool
    public var recommendedMaxWorkingSetBytes: UInt64

    public init(
        gpuName: String = "Apple Silicon GPU",
        hasApple7: Bool = true,
        hasApple8: Bool = false,
        hasApple9: Bool = false,
        hasApple10: Bool = false,
        hasMetal4: Bool = false,
        recommendedMaxWorkingSetBytes: UInt64 = 8 * 1024 * 1024 * 1024
    ) {
        self.gpuName = gpuName
        self.hasApple7 = hasApple7
        self.hasApple8 = hasApple8
        self.hasApple9 = hasApple9
        self.hasApple10 = hasApple10
        self.hasMetal4 = hasMetal4
        self.recommendedMaxWorkingSetBytes = recommendedMaxWorkingSetBytes
    }

    /// Capabilities required for the M5+ High tier.
    public var supportsHighTier: Bool {
        (hasApple10 || hasApple9) && recommendedMaxWorkingSetBytes >= 8 * 1024 * 1024 * 1024
    }
}

/// Concrete render quality tier.
public enum QualityTier: String, CaseIterable, Codable, Identifiable, Sendable {
    case essential
    case balanced
    case high
    case classic

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .essential: return "Essential"
        case .balanced: return "Balanced"
        case .high: return "High"
        case .classic: return "Classic"
        }
    }
}

/// User-facing Graphics quality choice in Settings.
public enum QualityTierChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic
    case essential
    case balanced
    case high
    case classic
    case custom

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .essential: return "Essential"
        case .balanced: return "Balanced"
        case .high: return "High"
        case .classic: return "Classic"
        case .custom: return "Custom"
        }
    }

    /// Options shown in the Settings picker (Custom appears when an individual slider is changed).
    public static var pickerCases: [QualityTierChoice] { [.automatic, .essential, .balanced, .high, .classic] }
}

/// Detects Apple Silicon chip class, memory, and Metal capabilities to pick the default quality tier.
public struct HardwareProfile: Equatable, Hashable, Codable, Sendable {
    public var cpuBrand: String
    public var physicalMemoryBytes: UInt64
    public var capabilities: GPUCapabilities
    public var defaultTier: QualityTier

    public init(cpuBrand: String, physicalMemoryBytes: UInt64, capabilities: GPUCapabilities) {
        self.cpuBrand = cpuBrand
        self.physicalMemoryBytes = physicalMemoryBytes
        self.capabilities = capabilities
        self.defaultTier = HardwareProfile.classify(
            cpuBrand: cpuBrand,
            physicalMemoryBytes: physicalMemoryBytes,
            capabilities: capabilities
        )
    }

    public var isM5OrNewer: Bool {
        HardwareProfile.appleGeneration(from: cpuBrand).map { $0 >= 5 } ?? false
    }

    public var memoryGB: Int {
        Int((Double(physicalMemoryBytes) / 1_073_741_824.0).rounded())
    }

    /// Pure classification function for deterministic unit testing across all chip families.
    public static func classify(
        cpuBrand: String,
        physicalMemoryBytes: UInt64,
        capabilities: GPUCapabilities
    ) -> QualityTier {
        let sixteenGB: UInt64 = 16 * 1024 * 1024 * 1024
        if physicalMemoryBytes < sixteenGB {
            return .essential
        }
        guard let gen = appleGeneration(from: cpuBrand) else {
            return .essential
        }
        let lower = cpuBrand.lowercased()
        let isProOrHigher = lower.contains("pro") || lower.contains("max") || lower.contains("ultra")
        if gen == 1 {
            return isProOrHigher ? .balanced : .essential
        }
        if gen >= 2 && gen <= 4 {
            return .balanced
        }
        // M5 and newer: High if the GPU reports the required capabilities, otherwise Balanced.
        return capabilities.supportsHighTier ? .high : .balanced
    }

    /// Extracts the numeric Apple Silicon generation (e.g. "Apple M5" -> 5, "Apple M1 Max" -> 1).
    public static func appleGeneration(from cpuBrand: String) -> Int? {
        let tokens = cpuBrand.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
        for tok in tokens {
            let s = tok.uppercased()
            if s.hasPrefix("M"), s.count >= 2 {
                let digits = s.dropFirst().prefix(while: { $0.isNumber })
                if let n = Int(digits), n >= 1 { return n }
            }
        }
        return nil
    }

    public static func currentCPUBrand() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Unknown" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func detect(capabilities: GPUCapabilities = GPUCapabilities()) -> HardwareProfile {
        HardwareProfile(
            cpuBrand: currentCPUBrand(),
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory,
            capabilities: capabilities
        )
    }
}
