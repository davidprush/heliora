import Foundation
import HelioraCore

/// Inputs and results of the Maneuver Planner.
struct PlannerState {
    var origin = BodyID.earth
    var destination = BodyID.mars
    var kind = TransferKind.ballistic
    var plan: TransferPlan?
    var alternative: TransferPlan?
    var isWorking = false
    var message: String?
    /// Hand-made burn in the ship's orbit. Speeds in km/s, delay in seconds.
    var prograde = 0.0, normal = 0.0, radial = 0.0, delay = 600.0
    fileprivate var request = 0
}

extension AppModel {
    /// Works out both kinds of trip away from the main thread and shows the chosen one.
    func solveTransfer() {
        guard planner.origin != planner.destination else { planner.plan = nil; planner.alternative = nil; planner.message = "Choose two different bodies."; return }
        planner.request += 1
        planner.isWorking = true
        planner.message = nil
        let request = planner.request, a = planner.origin, b = planner.destination, now = simulation.time, ship = simulation.specification, propellant = simulation.ship.propellant
        let work = { () -> (TransferPlan?, TransferPlan) in
            (TransferPlanner.bestBallistic(from: a, to: b, after: now), TransferPlanner.torch(from: a, to: b, departure: now, ship: ship, propellant: max(propellant, 1000)))
        }
        if isStill { accept(work(), request) } else {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in let r = work(); DispatchQueue.main.async { self?.accept(r, request) } }
        }
    }

    /// Sets up the planner for a trip and works it out.
    public func showPlan(from a: BodyID, to b: BodyID) {
        planner.origin = a; planner.destination = b; planner.kind = .ballistic
        orreryCamera.distance = b == .mars || b == .venus ? 66 : 100
        orreryCamera.pitch = 0.95
        solveTransfer()
        if simulation.ship.reference == a { commitPlan(); notice = nil }
    }
    /// Refreshes the shown values after the simulation was changed directly.
    public func sync() { refresh() }

    private func accept(_ r: (TransferPlan?, TransferPlan), _ request: Int) {
        guard request == planner.request else { return }
        planner.isWorking = false
        planner.plan = planner.kind == .ballistic ? r.0 : r.1
        planner.alternative = planner.kind == .ballistic ? r.1 : r.0
        if planner.kind == .ballistic, r.0 == nil { planner.message = "No ballistic window was found. Try the torch." }
    }

    func choose(_ kind: TransferKind) {
        guard kind != planner.kind else { return }
        planner.kind = kind
        if planner.plan != nil || planner.alternative != nil { (planner.plan, planner.alternative) = (planner.alternative, planner.plan) }
    }

    /// Puts the departure burn of a ballistic plan on the flight computer, or starts a torch trip.
    func commitPlan() {
        guard let plan = planner.plan else { return }
        if plan.kind == .torch {
            guard simulation.ship.reference == plan.origin else { show(StagingError.elsewhere(simulation.ship.reference).description); return }
            beginTransfer(plan.destination)
            tab = .flight
            return
        }
        do {
            let node = try TransferPlanner.stagedNode(for: plan, simulation: simulation)
            simulation.issue(.target(plan.destination))
            planner.prograde = node.prograde; planner.normal = node.normal; planner.radial = node.radial; planner.delay = node.time - simulation.time
            simulation.issue(.plan(node))
            show("Burn staged for \(node.time.label)")
        } catch { show("\(error)") }
        refresh()
    }

    /// Follows the sliders.
    func updateNode(movesTime: Bool = false) {
        guard simulation.transfer == nil else { return }
        let p = planner
        guard abs(p.prograde) + abs(p.normal) + abs(p.radial) > 1e-6 else { if simulation.node != nil { simulation.issue(.plan(nil)) }; refresh(); return }
        simulation.issue(.plan(ManeuverNode(time: movesTime ? simulation.time + p.delay : simulation.node?.time ?? simulation.time + p.delay, prograde: p.prograde, normal: p.normal, radial: p.radial)))
        refresh()
    }
    func clearNode() {
        planner.prograde = 0; planner.normal = 0; planner.radial = 0
        simulation.issue(.plan(nil))
        refresh()
    }
}
