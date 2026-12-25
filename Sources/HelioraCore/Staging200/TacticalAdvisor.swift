import Foundation
import simd

/// What AURELIA-9 is told. It is a plain value, so advice can be replayed and tested.
public struct TacticalSituation: Sendable {
    public var time: SimulationTime
    public var ship: StateVector
    public var deltaV: Double
    public var radiatorLoad: Double
    public var tracks: [SensorTrack]
    /// Live ship state. Left out, the advisor assumes a whole ship with extended radiators.
    public var attitude: simd_quatd?
    public var thermalState = ThermalState.nominal
    public var sinkLevel = 0.0
    public var radiatorsOut = true
    public var sensorsActive = false
    public var damage: ShipDamage?
    public var selected: UUID?
    public init(time: SimulationTime, ship: StateVector, deltaV: Double, radiatorLoad: Double, tracks: [SensorTrack]) {
        self.time = time; self.ship = ship; self.deltaV = deltaV; self.radiatorLoad = radiatorLoad; self.tracks = tracks
    }
    /// What the ship's own sensors and gauges say now. Contacts that are not tracked are not in it.
    public init(_ s: Simulation) {
        self.init(time: s.time, ship: s.shipState, deltaV: s.deltaVRemaining, radiatorLoad: s.radiatorLoad, tracks: s.systems.tracks)
        attitude = s.ship.attitude
        thermalState = s.systems.thermal.state; sinkLevel = s.systems.thermal.sinkLevel; radiatorsOut = s.systems.thermal.command > 0.5
        sensorsActive = s.systems.sensors.isActive; damage = s.systems.damage; selected = s.systems.selected
    }
}

public enum TacticalAction: Hashable, Sendable {
    case hold, coolDown, engage(track: UUID, mount: String), evade(Vec3), withdraw
    case extendRadiators, seal(Compartment), repair(Compartment), sharpen(track: UUID), face(track: UUID)

    /// The commands that carry the advice out, when a single press can.
    public var commands: [ShipCommand] {
        switch self {
        case .hold, .evade, .withdraw: []
        case .coolDown: [.throttle(0)]
        case .extendRadiators: [.radiators(1)]
        case .seal(let c): [.isolate(c, true)]
        case .repair(let c): [.repair(c)]
        case .sharpen(let id): [.track(id), .radar(true)]
        case .face(let id): [.track(id), .hold(.contact)]
        case .engage(let id, let mount): [.track(id), .fire(mount: mount)]
        }
    }
    public var title: String {
        switch self {
        case .hold: "Hold course"
        case .coolDown: "Cut throttle"
        case .extendRadiators: "Extend radiators"
        case .seal(let c): "Seal \(c.title.lowercased())"
        case .repair(let c): "Repair \(c.title.lowercased())"
        case .sharpen: "Turn on radar"
        case .face: "Face contact"
        case .engage(_, let mount): "Fire \(mount) mount"
        case .evade: "Evade"
        case .withdraw: "Withdraw"
        }
    }
}

public struct TacticalRecommendation: Hashable, Sendable {
    public var action: TacticalAction
    /// 0 to 1.
    public var confidence: Double
    /// One sentence the crew can read or hear.
    public var reason: String
    public init(action: TacticalAction, confidence: Double, reason: String) { self.action = action; self.confidence = confidence; self.reason = reason }
}

/// AURELIA-9 is scored array mathematics, never a language model.
public protocol TacticalAdvisorProtocol: Sendable {
    func recommend(_ situation: TacticalSituation) -> [TacticalRecommendation]
}

/// Rule-based stand-in that proves the interface.
public struct BaselineAdvisor: TacticalAdvisorProtocol {
    public var mounts: [WeaponMount]
    public var resolver: any EngagementResolver
    public init(mounts: [WeaponMount] = WeaponMount.stagedMounts, resolver: any EngagementResolver = BallisticResolver()) { self.mounts = mounts; self.resolver = resolver }

    public func recommend(_ s: TacticalSituation) -> [TacticalRecommendation] {
        var out: [TacticalRecommendation] = []
        if s.radiatorLoad > 0.9 { out.append(.init(action: .coolDown, confidence: min(1, s.radiatorLoad), reason: "Radiators are near their limit.")) }
        if !s.radiatorsOut, s.radiatorLoad > 0.6 || s.sinkLevel > 0.5 {
            out.append(.init(action: .extendRadiators, confidence: min(1, max(s.radiatorLoad, s.sinkLevel) + 0.1), reason: String(format: "The hull is at %.0f%% load with the radiators folded.", s.radiatorLoad * 100)))
        }
        if let d = s.damage {
            if d.leakRate > 0 { out.append(.init(action: .seal(.tanks), confidence: 0.97, reason: String(format: "The tanks lose %.0f kg of propellant a second.", d.leakRate))) }
            if let c = Compartment.radiators.filter({ !d[$0].isIsolated && d[$0].integrity < 0.5 }).min(by: { d[$0].integrity < d[$1].integrity }), d.coolant < 0.9 {
                out.append(.init(action: .seal(c), confidence: 0.88, reason: String(format: "%@ leaks coolant. %.0f%% of the charge is left.", c.title, d.coolant * 100)))
            }
            // Flying and seeing come first, then cooling, then the rest.
            let order: [Compartment] = [.reactor, .nozzle, .avionics, .tanks] + Compartment.radiators + Compartment.thrusters + [.flightDeck, .structure] + Compartment.mounts
            if d.repairing == nil, d.spares > 0, let c = order.first(where: { d[$0].integrity < 0.5 }) ?? order.first(where: { d[$0].integrity < 0.9 }) {
                out.append(.init(action: .repair(c), confidence: d[c].integrity < 0.5 ? 0.92 : 0.70, reason: String(format: "%@ is at %.0f%%. Spares are on board.", c.title, d[c].integrity * 100)))
            }
        }
        for track in s.tracks where track.classification == .hostile && !track.isDisabled {
            // A wide error means that a shot is wasted. Sharpen the track first.
            if s.attitude != nil, track.uncertainty > 0.2 {
                if !s.sensorsActive, (track.state.position - s.ship.position).length < SensorSuite.radarReach {
                    out.append(.init(action: .sharpen(track: track.id), confidence: 0.66, reason: "\(track.name ?? "The contact") is known only to within \(Readout.distance(track.uncertainty)). Radar narrows that, and gives the ship away."))
                }
                continue
            }
            let line = (track.state.position - s.ship.position).normalizedOrZero, range = (track.state.position - s.ship.position).length
            func bears(_ m: WeaponMount) -> Bool { s.attitude.map { $0.act(m.boresight).dot(line) > cos(m.arc) && range < m.reach } ?? true }
            if s.attitude != nil, range < WeaponMount.stagedMounts[0].reach, !mounts.contains(where: bears) {
                out.append(.init(action: .face(track: track.id), confidence: 0.60, reason: "No mount bears on \(track.name ?? "the contact")."))
                continue
            }
            let best = mounts.filter(bears).compactMap { m in resolver.solution(mount: m, shooter: s.ship, track: track).map { (m, $0) } }.max { $0.1.hitProbability < $1.1.hitProbability }
            if let (mount, shot) = best {
                out.append(.init(action: .engage(track: track.id, mount: mount.id), confidence: min(0.99, shot.hitProbability),
                                 reason: String(format: shot.flightTime < 0.1 ? "The %@ mount hits at once, with a %.0f%% chance." : "The %@ mount hits in \(String(format: "%.1f", shot.flightTime)) s, with a %.0f%% chance.", mount.id, min(99, shot.hitProbability * 100))))
            }
        }
        if out.isEmpty { out.append(.init(action: .hold, confidence: 1, reason: s.tracks.isEmpty ? "No hostile tracks." : "No threats. \(s.tracks.count) contacts tracked.")) }
        return out.sorted { $0.confidence > $1.confidence }
    }
}
