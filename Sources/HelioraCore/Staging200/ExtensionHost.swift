import Foundation

/// How Version 2.0.0 systems plug into the running simulation.
///
/// An extension sees every event, is stepped with the same simulated time as the ship, and answers with commands.
/// It never edits the engine's state directly, so the flight model stays the only owner of the ship.
public protocol SimulationExtension: AnyObject {
    var identifier: String { get }
    func handle(_ event: SimulationEvent)
    func step(seconds: Double, simulation: Simulation) -> [ExtensionCommand]
}

public enum ExtensionCommand: Hashable, Sendable {
    case setTarget(BodyID)
    case post(SimulationEvent)
    /// A sudden velocity change in km/s, for example recoil or a hit.
    case applyImpulse(Vec3)
    /// Joules put straight into the coolant loop.
    case addHeat(Double)
    /// A hit on the ship. The direction is heliocentric.
    case damage(ImpactReport)
    /// Adds an object for the sensors to find, or removes one.
    case spawn(Contact)
    case remove(UUID)
    /// Asks the ship to do something, under the same rules as the crew.
    case command(ShipCommand)
}

public final class ExtensionHost {
    public private(set) var extensions: [any SimulationExtension] = []
    public init() {}

    public func register(_ item: any SimulationExtension) {
        extensions.removeAll { $0.identifier == item.identifier }
        extensions.append(item)
    }
    public func remove(_ identifier: String) { extensions.removeAll { $0.identifier == identifier } }

    func broadcast(_ event: SimulationEvent) { for item in extensions { item.handle(event) } }
    func step(seconds: Double, simulation: Simulation, apply: (ExtensionCommand) -> Void) {
        for item in extensions { item.step(seconds: seconds, simulation: simulation).forEach(apply) }
    }
}
