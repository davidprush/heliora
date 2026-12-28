import Foundation
import simd

/// Worlds supported for unbroken orbit-to-surface aerobraking and powered descent.
public enum DescentWorld: String, CaseIterable, Codable, Sendable, Identifiable {
    case mars, titan, luna, europa

    public var id: String { rawValue }

    public var bodyID: BodyID {
        switch self {
        case .mars: return .mars
        case .titan: return .titan
        case .luna: return .moon
        case .europa: return .europa
        }
    }

    public var title: String {
        switch self {
        case .mars: return "Mars"
        case .titan: return "Titan"
        case .luna: return "Luna"
        case .europa: return "Europa"
        }
    }

    public var outpostName: String {
        switch self {
        case .mars: return "Jezero Ridge Outpost"
        case .titan: return "Kraken Mare Outpost"
        case .luna: return "Tranquillitatis Base"
        case .europa: return "Conamara Cryo-Post"
        }
    }

    public var hasAtmosphere: Bool {
        self == .mars || self == .titan
    }

    /// Surface gravitational acceleration in m/s².
    public var surfaceGravityMs2: Double {
        switch self {
        case .mars: return 3.721
        case .titan: return 1.352
        case .luna: return 1.625
        case .europa: return 1.315
        }
    }

    /// Atmospheric entry interface altitude in km (or powered descent start altitude for airless worlds).
    public var entryInterfaceKm: Double {
        switch self {
        case .mars: return 125.0
        case .titan: return 420.0
        case .luna: return 45.0
        case .europa: return 40.0
        }
    }

    /// Surface atmospheric density in kg/m³ (0 for airless worlds).
    public var surfaceDensityKgM3: Double {
        switch self {
        case .mars: return 0.020
        case .titan: return 5.30
        case .luna, .europa: return 0.0
        }
    }

    /// Atmospheric scale height in km.
    public var scaleHeightKm: Double {
        switch self {
        case .mars: return 11.1
        case .titan: return 40.0
        case .luna, .europa: return 1.0
        }
    }

    /// Approximate speed of sound in m/s for atmospheric worlds.
    public var speedOfSoundMs: Double {
        switch self {
        case .mars: return 240.0
        case .titan: return 195.0
        case .luna, .europa: return 1.0
        }
    }

    /// Sutton-Graves convective heating constant (W / (m^2 * (kg/m^3)^0.5 * (m/s)^3 * m^-0.5)).
    public var suttonGravesK: Double {
        switch self {
        case .mars: return 1.9027e-4
        case .titan: return 1.7415e-4
        case .luna, .europa: return 0.0
        }
    }

    /// Initial orbital speed in km/s prior to deorbit burn.
    public var orbitalSpeedKmS: Double {
        switch self {
        case .mars: return 5.45
        case .titan: return 3.15
        case .luna: return 1.66
        case .europa: return 1.43
        }
    }

    /// Maximum heat-shield thermal rating in Kelvin.
    public var heatShieldLimitK: Double {
        switch self {
        case .mars: return 2350.0
        case .titan: return 1850.0
        case .luna, .europa: return 950.0
        }
    }
}

/// Unbroken flight phases bridging orbital station departure to surface outpost touchdown.
public enum OrbitToSurfacePhase: String, CaseIterable, Codable, Sendable, Identifiable {
    case orbit
    case deorbitBurn
    case atmosphericEntry
    case aerobraking
    case poweredDescent
    case touchdown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .orbit: return "Orbit"
        case .deorbitBurn: return "Deorbit"
        case .atmosphericEntry: return "Entry"
        case .aerobraking: return "Aerobrake"
        case .poweredDescent: return "Descent"
        case .touchdown: return "Touchdown"
        }
    }
}

/// Live physics telemetry for seamless orbit-to-surface flight.
public struct OrbitToSurfaceTelemetry: Equatable, Sendable {
    public var world: DescentWorld
    public var phase: OrbitToSurfacePhase
    public var isActive: Bool
    /// Normalized descent progress from 0 (orbit) to 1 (touchdown).
    public var progress: Double
    public var altitudeKm: Double
    public var mach: Double
    public var airDensityKgM3: Double
    public var dynamicPressureKPa: Double
    /// Convective stagnation heat flux in W/cm².
    public var stagnationHeatFluxWcm2: Double
    public var heatShieldTempK: Double
    public var ablatorMarginPercent: Double
    /// Visual plasma sheath strength 0...1.
    public var plasmaSheathIntensity: Double
    /// Powered descent retro-torch throttle 0...1.
    public var retroThrottle: Double
    /// Near-surface regolith / ice dust kickup 0...1.
    public var groundEffectDust: Double
    public var glideSlopeErrorDeg: Double
    public var verticalVelocityMs: Double
    public var horizontalVelocityMs: Double
    public var outpostDistanceKm: Double
    public var elapsedSeconds: Double

    public var isThermalNominal: Bool {
        heatShieldTempK <= world.heatShieldLimitK * 0.92 && ablatorMarginPercent > 15.0
    }

    public static let idle = OrbitToSurfaceTelemetry(
        world: .mars,
        phase: .orbit,
        isActive: false,
        progress: 0,
        altitudeKm: 240,
        mach: 0,
        airDensityKgM3: 0,
        dynamicPressureKPa: 0,
        stagnationHeatFluxWcm2: 0,
        heatShieldTempK: 290,
        ablatorMarginPercent: 100,
        plasmaSheathIntensity: 0,
        retroThrottle: 0,
        groundEffectDust: 0,
        glideSlopeErrorDeg: 0,
        verticalVelocityMs: 0,
        horizontalVelocityMs: 3450,
        outpostDistanceKm: 920,
        elapsedSeconds: 0
    )
}

/// Deterministic orbit-to-surface flight state machine bridging orbital stations to surface outposts.
public struct OrbitToSurfaceEngine: Sendable {
    public private(set) var telemetry: OrbitToSurfaceTelemetry = .idle
    public var isActive: Bool { telemetry.isActive }
    public var world: DescentWorld { telemetry.world }
    public var phase: OrbitToSurfacePhase { telemetry.phase }

    public init() {}

    /// Starts an unbroken descent profile from low orbit toward the target world's surface outpost.
    public mutating func begin(world: DescentWorld) {
        stage(world: world, phase: .orbit, progress: 0.0)
    }

    /// Stages the descent engine at a specific phase and normalized progress (0...1) with consistent physics.
    public mutating func stage(world: DescentWorld, phase: OrbitToSurfacePhase, progress: Double? = nil) {
        let resolvedPhase: OrbitToSurfacePhase
        if !world.hasAtmosphere && (phase == .atmosphericEntry || phase == .aerobraking) {
            resolvedPhase = .poweredDescent
        } else {
            resolvedPhase = phase
        }

        let u: Double
        if let p = progress {
            u = min(1.0, max(0.0, p))
        } else {
            switch resolvedPhase {
            case .orbit: u = 0.04
            case .deorbitBurn: u = 0.16
            case .atmosphericEntry: u = 0.44
            case .aerobraking: u = 0.64
            case .poweredDescent: u = 0.86
            case .touchdown: u = 1.0
            }
        }

        var t = computeTelemetry(world: world, progress: u, elapsed: u * 480.0)
        t.phase = resolvedPhase
        t.isActive = true
        telemetry = t
    }

    /// Advances the unbroken orbit-to-surface trajectory by dt seconds.
    public mutating func advance(dt: Double) {
        guard telemetry.isActive, dt > 0 else { return }
        let totalDuration = 480.0
        let nextElapsed = min(totalDuration, telemetry.elapsedSeconds + dt)
        let u = min(1.0, nextElapsed / totalDuration)
        var t = computeTelemetry(world: telemetry.world, progress: u, elapsed: nextElapsed)
        t.isActive = true
        telemetry = t
    }

    /// Steps directly to the next valid phase for the active world.
    public mutating func advancePhase() {
        let valid = validPhases(for: telemetry.world)
        guard let idx = valid.firstIndex(of: telemetry.phase) else {
            stage(world: telemetry.world, phase: valid[0])
            return
        }
        let next = valid[min(idx + 1, valid.count - 1)]
        stage(world: telemetry.world, phase: next)
    }

    /// Stops and clears the orbit-to-surface descent profile.
    public mutating func stop() {
        telemetry.isActive = false
    }

    public func validPhases(for world: DescentWorld) -> [OrbitToSurfacePhase] {
        if world.hasAtmosphere {
            return [.orbit, .deorbitBurn, .atmosphericEntry, .aerobraking, .poweredDescent, .touchdown]
        }
        return [.orbit, .deorbitBurn, .poweredDescent, .touchdown]
    }

    private func computeTelemetry(world: DescentWorld, progress u: Double, elapsed: Double) -> OrbitToSurfaceTelemetry {
        let phase: OrbitToSurfacePhase
        if u >= 0.995 {
            phase = .touchdown
        } else if u >= 0.74 {
            phase = .poweredDescent
        } else if world.hasAtmosphere && u >= 0.54 {
            phase = .aerobraking
        } else if world.hasAtmosphere && u >= 0.28 {
            phase = .atmosphericEntry
        } else if u >= 0.10 {
            phase = .deorbitBurn
        } else {
            phase = .orbit
        }

        // Altitude curve from low orbit down to 0 km at touchdown.
        let startAltKm = world.hasAtmosphere ? world.entryInterfaceKm * 1.35 : world.entryInterfaceKm * 2.2
        let altitudeKm: Double
        if u >= 0.995 {
            altitudeKm = 0.0
        } else {
            let decay = pow(1.0 - u, world.hasAtmosphere ? 2.35 : 1.55)
            altitudeKm = max(0.0, startAltKm * decay)
        }

        // Horizontal and vertical velocity curves (m/s).
        let vOrb = world.orbitalSpeedKmS * 1000.0
        let horizMs: Double
        let vertMs: Double
        if u >= 0.995 {
            horizMs = 0.0
            vertMs = -1.2
        } else if u >= 0.74 {
            let d = (u - 0.74) / 0.26
            let entryExitSpeed = world.hasAtmosphere ? 420.0 : vOrb * 0.62
            horizMs = max(0.0, entryExitSpeed * pow(1.0 - d, 1.8))
            vertMs = -(48.0 * (1.0 - d) + 1.8)
        } else if world.hasAtmosphere && u >= 0.28 {
            let d = (u - 0.28) / 0.46
            horizMs = vOrb * (0.98 - 0.85 * pow(d, 1.35))
            vertMs = -(180.0 * sin(d * .pi) + 35.0)
        } else {
            horizMs = vOrb * (1.0 - 0.08 * (u / 0.28))
            vertMs = -(18.0 * (u / 0.28))
        }

        let speedMs = hypot(horizMs, vertMs)

        // Exponential atmospheric density & Sutton-Graves heating for Mars & Titan.
        let density: Double
        let mach: Double
        let dynPressureKPa: Double
        let heatFluxWcm2: Double
        let shieldTempK: Double
        let ablatorPct: Double
        let plasma: Double

        if world.hasAtmosphere && altitudeKm <= world.entryInterfaceKm * 1.35 {
            density = world.surfaceDensityKgM3 * exp(-altitudeKm / max(world.scaleHeightKm, 0.1))
            mach = speedMs / world.speedOfSoundMs
            dynPressureKPa = 0.5 * density * speedMs * speedMs / 1000.0
            // Nose radius r_n = 2.4 m for ISV Meridian lifting body; convert W/m² -> W/cm² (÷ 10_000).
            let qWm2 = world.suttonGravesK * sqrt(max(density, 0) / 2.4) * pow(speedMs, 3.0)
            heatFluxWcm2 = min(420.0, qWm2 / 10_000.0)
            // Radiative equilibrium (Stefan-Boltzmann emissivity 0.85) blended with thermal mass floor.
            let eqTemp = pow(max(qWm2, 0) / (0.85 * 5.670374e-8), 0.25)
            shieldTempK = min(world.heatShieldLimitK * 0.88, max(295.0, eqTemp * 0.92))
            let heatLoadFrac = min(1.0, max(0.0, (u - 0.26) / 0.50))
            let peakDepletion = world == .mars ? 24.0 : 14.0
            ablatorPct = max(45.0, 100.0 - peakDepletion * heatLoadFrac)
            plasma = min(1.0, max(0.0, (heatFluxWcm2 / 22.0) * min(1.0, max(0.0, (mach - 3.0) / 6.0))))
        } else {
            density = 0.0
            mach = 0.0
            dynPressureKPa = 0.0
            heatFluxWcm2 = 0.0
            shieldTempK = phase == .poweredDescent ? 360.0 : 285.0
            ablatorPct = 100.0
            plasma = 0.0
        }

        // Powered descent retro-burn & ground-effect dust kickup.
        let retroThrottle: Double
        if phase == .deorbitBurn {
            retroThrottle = 0.55
        } else if phase == .poweredDescent {
            let d = min(1.0, max(0.0, (u - 0.74) / 0.26))
            retroThrottle = (0.88 - 0.42 * d).clamped(0.28, 0.95)
        } else {
            retroThrottle = 0.0
        }

        let groundDust: Double
        if phase == .poweredDescent && altitudeKm < 1.8 {
            groundDust = min(1.0, max(0.0, (1.8 - altitudeKm) / 1.8)) * retroThrottle
        } else {
            groundDust = 0.0
        }

        let glideError = phase == .touchdown ? 0.0 : (0.18 + 0.42 * abs(sin(u * 9.5)))
        let outpostDist = max(0.0, (1.0 - u) * (world.hasAtmosphere ? 880.0 : 420.0))

        return OrbitToSurfaceTelemetry(
            world: world,
            phase: phase,
            isActive: true,
            progress: u,
            altitudeKm: altitudeKm,
            mach: mach,
            airDensityKgM3: density,
            dynamicPressureKPa: dynPressureKPa,
            stagnationHeatFluxWcm2: heatFluxWcm2,
            heatShieldTempK: shieldTempK,
            ablatorMarginPercent: ablatorPct,
            plasmaSheathIntensity: plasma,
            retroThrottle: retroThrottle,
            groundEffectDust: groundDust,
            glideSlopeErrorDeg: glideError,
            verticalVelocityMs: vertMs,
            horizontalVelocityMs: horizMs,
            outpostDistanceKm: outpostDist,
            elapsedSeconds: elapsed
        )
    }
}
