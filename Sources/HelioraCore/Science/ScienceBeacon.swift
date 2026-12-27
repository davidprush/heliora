import Foundation
import simd

/// A deployed surface science beacon recording real local environmental & geological readings.
public struct ScienceBeacon: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let body: BodyID
    public let label: String
    public let point: SurfacePoint
    public let deployedAt: SimulationTime
    /// Local offset from the landed ship in metres (East, North) for 3D pylon placement.
    public let eastMeters: Double
    public let northMeters: Double
    /// Local surface gravity in m/s².
    public let gravity: Double
    /// Surface atmospheric pressure in bar.
    public let pressure: Double
    /// Surface temperature in Kelvin.
    public let temperature: Double
    /// Solar elevation angle in degrees.
    public let solarElevation: Double
    /// Ambient particle radiation dose rate in mSv/h.
    public let radiationMSvPerHour: Double
    /// Body-specific geological classification at this site.
    public let geology: String

    public init(id: UUID = UUID(), body: BodyID, label: String, point: SurfacePoint, deployedAt: SimulationTime, eastMeters: Double, northMeters: Double, gravity: Double, pressure: Double, temperature: Double, solarElevation: Double, radiationMSvPerHour: Double, geology: String) {
        self.id = id; self.body = body; self.label = label; self.point = point; self.deployedAt = deployedAt
        self.eastMeters = eastMeters; self.northMeters = northMeters
        self.gravity = gravity; self.pressure = pressure; self.temperature = temperature
        self.solarElevation = solarElevation; self.radiationMSvPerHour = radiationMSvPerHour; self.geology = geology
    }

    public static func geologyNote(for body: BodyID, latitude: Double) -> String {
        switch body {
        case .mars: abs(latitude) > 65 ? "CO₂ / Water-Ice Polar Cap" : "Iron-Oxide Basaltic Regolith"
        case .moon: "Anorthositic Highland Regolith"
        case .earth: "Silicate Continental Crust"
        case .titan: "Hydrocarbon Tholin & Water-Ice Bedrock"
        case .europa: "Fractured Cryo-Silicate Ice Shell"
        case .enceladus: "Fresh Cryovolcanic Ice Plume Deposit"
        case .io: "Sulfur-Silicate Volcanic Plain"
        case .venus: "High-Pressure Basaltic Shield"
        case .mercury: "Space-Weathered Silicate Regolith"
        case .ceres: "Carbonaceous Phyllosilicate & Brine Salt"
        case .pluto: "Nitrogen–Methane Glacial Plain"
        case .triton: "Cryogenic Nitrogen Ice Crust"
        default: "Silicate-Ice Planetary Regolith"
        }
    }
}

public enum MissionLogCategory: String, Codable, Sendable {
    case science, surface, navigation, docking, solar
}

/// Chronological entry in the ship's Mission Log.
public struct MissionLogEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let timestamp: SimulationTime
    public let title: String
    public let detail: String
    public let category: MissionLogCategory

    public init(id: UUID = UUID(), timestamp: SimulationTime, title: String, detail: String, category: MissionLogCategory) {
        self.id = id; self.timestamp = timestamp; self.title = title; self.detail = detail; self.category = category
    }
}

extension Simulation {
    public func logMission(title: String, detail: String, category: MissionLogCategory) {
        missionLog.insert(MissionLogEntry(timestamp: time, title: title, detail: detail, category: category), at: 0)
        if missionLog.count > 64 { missionLog.removeLast(missionLog.count - 64) }
    }

    /// Deploys a surface science beacon at the rover's current location (or beside the ship if rover is stowed)
    /// and logs its telemetry readings into the Mission Log.
    @discardableResult
    public func deployScienceBeacon(label: String? = nil) -> ScienceBeacon? {
        guard surface.isLanded else { return nil }
        let id = ship.reference
        let east = rover.isDeployed ? rover.eastMeters + sin(rover.heading - 0.52) * 6.5 : 14.0
        let north = rover.isDeployed ? rover.northMeters + cos(rover.heading - 0.52) * 6.5 : 9.0
        let point = roverPlacement()?.point ?? readings.point
        let station = SurfaceStation(id, at: point.direction, time: time, sky: ephemeris)
        let wind = SolarWind.at(shipState.position, time: time, forcedStorm: forcedSolarStorm)
        let index = beacons.filter { $0.body == id }.count + 1
        let num = String(format: "%02d", index); let name = label ?? "\(Catalog.body(id).name) Beacon \(num)"
        let geo = ScienceBeacon.geologyNote(for: id, latitude: point.latitude)
        let beacon = ScienceBeacon(
            body: id, label: name, point: point, deployedAt: time,
            eastMeters: east, northMeters: north,
            gravity: station.gravity, pressure: station.pressure, temperature: station.temperature,
            solarElevation: station.sun, radiationMSvPerHour: wind.radiationMSvPerHour, geology: geo
        )
        beacons.append(beacon)
        let detail = String(format: "g=%.2f m/s², P=%.3f bar, T=%.0f K, Sun=%.1f°, %@", beacon.gravity, beacon.pressure, beacon.temperature, beacon.solarElevation, beacon.geology)
        logMission(title: "Beacon Deployed: \(name)", detail: detail, category: .science)
        return beacon
    }
}
