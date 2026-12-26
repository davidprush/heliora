import Foundation
import simd

/// Flight close to a body: air, ground, landing gear and the lift engines. Everything here works in the ecliptic axes of the
/// reference body, and the ground turns underneath.
extension Simulation {
    /// Feet of the landing gear and the lowest points of the hull in ship axes, in metres.
    public static let gearFeet = [Vec3(16, 0, -5.6), Vec3(-15, 8.6, -5.6), Vec3(-15, -8.6, -5.6)]
    static let hullPoints = [Vec3(28, 0, -0.6), Vec3(6, 0, -2.7), Vec3(-30, 0, -2.3), Vec3(-18, 17, -0.9), Vec3(-18, -17, -0.9), Vec3(-6, 0, 7)]
    static let bellyDepth = 2.75, gearDepth = 5.6
    /// Most the lift engines give, in km/s², and how fast an assist may change speed.
    static let liftLimit = 0.036, assistLimit = 0.009
    /// Exhaust speed of the lift engines in km/s.
    static let liftExhaust = 200.0
    /// The gear settles this far under the ship's weight, in metres.
    static let gearSag = 0.35

    private struct Near {
        var ground: GroundModel, toFixed: simd_quatd, fixed: Vec3, up: Vec3, height: Double
        /// Height of the ship's centre over the ground in km, and its speed over the ground in km/s.
        var clearance: Double, relative: Vec3, spin: Vec3
        /// Height over the 1 bar level or the mean radius, for the air.
        var airHeight: Double
    }

    private func near(_ ground: GroundModel) -> Near {
        let body = ground.body, q = body.orientation(at: time).inverse, p = ship.local.position, r = p.length, fixed = q.act(p) / r, spin = body.pole * (body.spin.radians / Astro.day)
        let height = ground.height(fixed), relative = ship.local.velocity - spin.cross(p)
        return Near(ground: ground, toFixed: q, fixed: fixed, up: p / r, height: height, clearance: r - body.radius - height, relative: relative, spin: spin, airHeight: ground.field == nil ? r - body.radius - height : r - body.radius)
    }
    /// Height over the mean radius, or over the flattened 1 bar level of a giant.
    private func quickAltitude(_ ground: GroundModel) -> Double {
        let p = ship.local.position, r = p.length
        return ground.field == nil ? r - ground.body.figure.radius(Vec3(0, 0, p.dot(ground.body.pole) / r)) : r - ground.body.radius
    }
    /// The ground model when the ship is close enough for it to matter.
    private func activeGround() -> GroundModel? {
        guard transfer == nil, voyage == nil, !isBurningNode, !isDocked, let ground = GroundModel.of(ship.reference) else { return nil }
        return surface.isLanded || surface.assist != nil || quickAltitude(ground) < ground.ceiling ? ground : nil
    }

    private func stepSize(_ n: Near) -> Double {
        let speed = max(n.relative.length, 0.004), density = n.ground.air?.density(at: n.airHeight) ?? 0
        var h = max(1 / 240.0, 0.03 * max(n.clearance - 0.012, 0) / speed)
        if density > 1e-6 { h = min(h, 0.1) }
        if density * speed * speed * 1e6 > 200 { h = min(h, 1 / 30.0) }
        if surface.assist != nil { h = min(h, 1 / 30.0) }
        return n.ground.floor != nil && n.airHeight < 0 ? min(h, 1 / 30.0) : min(max(h, 1 / 240.0), 2)
    }

    /// Highest warp near the ground, or nil away from it. A landed ship can wait at any warp.
    func surfaceWarp(frame: Double) -> Double? {
        guard let ground = activeGround() else { return nil }
        return surface.isLanded ? .infinity : max(1, 26 * stepSize(near(ground)) / frame)
    }

    /// One step near a body. Returns nil when the ship is in open space.
    func surfaceStep(limit: Double) -> Double? {
        guard let ground = activeGround() else { return nil }
        if surface.isLanded { return restStep(limit: limit, ground: ground) }
        let n = near(ground), body = ground.body, r = ship.local.position.length
        let h = max(min(limit, stepSize(n), sqrt(r * r * r / body.mu) * 0.01), min(limit, 1e-3))
        moveGear(seconds: h)

        let density = ground.air?.density(at: n.airHeight) ?? 0
        var push = Vec3.zero
        if surface.assist != nil, ship.propellant > 0 {
            push = assistAcceleration(n, density: density, seconds: h)
            usedThrottle = 0; ship.throttle = 0
            let mass = specification.dryMass + ship.propellant
            ship.propellant = max(0, ship.propellant * 1 - mass * push.length / Simulation.liftExhaust * h)
            if ship.propellant <= 0 { surface.assist = nil; emit(.propellantDepleted) }
            properAcceleration = push.length
        } else {
            surface.assist = nil
            liftOutput = .zero
            if !surface.touching { steer(seconds: h) }
            push = thrustAcceleration(seconds: h)
        }
        integrate(push, seconds: h, coasting: false)
        if density > 0 { flyThroughAir(n, density: density, seconds: h) }
        var landedNow = false
        if ground.field != nil { if n.clearance < 0.06 { landedNow = touchGround(ground, seconds: h) } } else { holdOverDeck(ground) }
        finishStep(seconds: h)
        if landedNow { settleDown(ground) }
        return h
    }

    // MARK: Air

    private func flyThroughAir(_ n: Near, density: Double, seconds h: Double) {
        let mass = specification.dryMass + ship.propellant, wind = airVelocity(n), v = ship.local.velocity - wind, speed = v.length * 1000
        let f = Aerodynamics.forces(air: ship.attitude.inverse.act(v) * 1000, density: density, mass: mass)
        // Exact for steady drag, so a long step can never turn the ship around.
        ship.local.velocity = wind + v / (1 + f.drag * speed * h) + ship.attitude.act(f.lift) / 1000 * h
        guard systems.rules.hasSystems else { return }
        let q = 0.5 * density * speed * speed / 1000, heat = Aerodynamics.heating(density: density, speed: speed, constant: n.ground.air?.heating ?? 0)
        systems.pendingHeat += heat * 1e6 * 120 * 0.012 * h
        if q > Aerodynamics.pressureLimit { strainHull(.structure, by: min(0.02, (q / Aerodynamics.pressureLimit - 1) * 0.02 * h)) }
        if heat > Aerodynamics.heatLimit { strainHull(.structure, by: min(0.02, (heat / Aerodynamics.heatLimit - 1) * 0.01 * h)) }
    }
    /// The air turns with the body and blows east or west.
    private func airVelocity(_ n: Near) -> Vec3 {
        let east = n.spin.normalizedOrZero.cross(n.up), giant = n.ground.floor != nil
        // Wind drops to a breeze near solid ground.
        let share = giant ? 1 : TerrainNoise.smooth(0.05, 12, n.clearance)
        return n.spin.cross(ship.local.position) + east * ((n.ground.air?.wind ?? 0) / 1000 * share * (n.ground.body.spin < 0 ? -1 : 1))
    }
    private func strainHull(_ c: Compartment, by loss: Double) {
        guard let now = systems.damage.strain(c, by: loss) else { return }
        emit(.compartmentDamaged(c, now))
        refreshPerformance()
    }

    /// Giants have no ground, so the lift engines catch the ship below the cloud tops.
    private func holdOverDeck(_ ground: GroundModel) {
        guard let floor = ground.floor else { return }
        let height = quickAltitude(ground), up = ship.local.position.normalizedOrZero
        if height < -floor * 0.8, surface.assist == nil {
            surface.assist = .hover(height: -floor * 0.8)
            emit(.deckFloor(ground.body.id))
        }
        if height < -floor {
            // The pressure hull goes no deeper.
            ship.local.position += up * (-floor - height)
            let sink = ship.local.velocity.dot(up)
            if sink < 0 { ship.local.velocity -= up * sink }
        }
    }

    // MARK: Gear and ground

    private func moveGear(seconds h: Double) {
        let goal = surface.gearDown ? (surface.gearHealth > 0.3 ? 1.0 : 0.45) : 0, step = h / 4
        surface.gearExtension += (goal - surface.gearExtension).clamped(-step, step)
    }

    /// Springs and dampers under each foot, and a hard stop under the hull. Returns true once the ship has come to rest.
    private func touchGround(_ ground: GroundModel, seconds h: Double) -> Bool {
        let body = ground.body, n = near(ground), g = body.surfaceGravity, soft = max(g, 1) / Simulation.gearSag, normal = n.toFixed.inverse.act(ground.normal(n.fixed))
        var force = Vec3.zero, torque = Vec3.zero, feet = 0, scrape = 0.0
        let spinning = ship.attitude.act(ship.angularVelocity), down = surface.gearExtension
        func press(_ p: Vec3, stiffness: Double) -> Double {
            let arm = ship.attitude.act(p), place = ship.local.position + arm / 1000, r = place.length, depth = (body.radius + ground.height(n.toFixed.act(place) / r) - r) * 1000
            guard depth > 0 else { return 0 }
            let v = n.relative * 1000 + spinning.cross(arm), closing = v.dot(normal), slide = v - normal * closing
            // A third of the ship rests on each foot, a little short of critically damped.
            let push = max(0, (stiffness * depth - 1.5 * stiffness.squareRoot() * closing * 1.73) / 3), grip = slide.length
            var f = normal * push
            if grip > 1e-6 { f -= slide / grip * min(0.9 * push, grip * 1.5) }
            force += f; torque += arm.cross(f)
            return depth
        }
        if down > 0.9 { for p in Simulation.gearFeet where press(p, stiffness: soft) > 0 { feet += 1 } }
        let gearCollapsed = down > 0.1 && down < 0.9
        if gearCollapsed { for p in Simulation.gearFeet where press(Vec3(p.x, p.y, -Simulation.bellyDepth - (Simulation.gearDepth - Simulation.bellyDepth) * down), stiffness: soft) > 0 { feet += 1 } }
        for p in Simulation.hullPoints { scrape = max(scrape, press(p, stiffness: soft * 5)) }
        guard feet > 0 || scrape > 0 else { surface.touching = false; surface.settled = 0; return false }

        let sink = -n.relative.dot(normal) * 1000
        switch surface.assist { case .takeOff, .ascend: if sink < 0.5 { return false }; default: break }
        if !surface.touching {
            surface.touching = true
            if surface.assist != nil { surface.assist = nil; liftOutput = .zero }
            ship.throttle = 0
            emit(.touchdown(max(sink, 0)))
            if feet > 0, scrape == 0, sink > 4, sink < 12, systems.rules.hasSystems {
                surface.gearHealth = max(0, surface.gearHealth - (sink - 3) / 9)
                emit(.gearDamaged)
            }
        }
        if (scrape > 0 && sink > 4) || sink >= 12 || n.clearance < 0.0008 { bounce(ground, speed: n.relative.length * 1000); return false }
        ship.local.velocity += force * h / 1000
        let t = ship.attitude.inverse.act(torque)
        ship.angularVelocity += Vec3(t.x / 60, t.y / 250, t.z / 300) * h
        ship.angularVelocity *= exp(-1.2 * h)
        let rate = ship.angularVelocity.length
        if rate > 1e-9 { ship.attitude = (ship.attitude * simd_quatd(angle: rate * h, axis: ship.angularVelocity / rate)).normalized }
        let still = near(ground).relative.length * 1000 < 0.15 && rate < 0.03
        surface.settled = still ? surface.settled + h : 0
        return surface.settled > 0.6
    }

    /// Too hard for the gear. The lift engines throw the ship back into a hover, and with full systems the hull pays for it.
    private func bounce(_ ground: GroundModel, speed: Double) {
        let n = near(ground), body = ground.body
        if systems.rules.hasSystems {
            surface.gearHealth = max(0, surface.gearHealth - 0.5)
            let mass = specification.dryMass + ship.propellant, down = ship.attitude.inverse.act(-n.up)
            strike(ImpactReport(energy: min(0.5 * mass * speed * speed, 4e9), direction: down, kind: .kinetic, roll: 0.5), direction: down)
        }
        let position = n.up * (body.radius + n.height + 0.08)
        ship.local = StateVector(position: position, velocity: n.spin.cross(position))
        ship.attitude = levelAttitude(up: n.up)
        ship.angularVelocity = .zero; ship.throttle = 0
        surface.touching = false; surface.settled = 0
        surface.assist = .hover(height: 0.08)
        emit(.hardContact(body.id))
    }

    private func levelAttitude(up: Vec3) -> simd_quatd {
        var f = ship.forward - up * ship.forward.dot(up)
        if f.length < 0.05 { let z = ship.attitude.act(Vec3(0, 0, 1)); f = -(z - up * z.dot(up)) }
        return .looking(along: f.length < 1e-6 ? up.anyPerpendicular : f, up: up).normalized
    }

    private func settleDown(_ ground: GroundModel) {
        let q = ground.body.orientation(at: time).inverse
        surface.rest = q.act(ship.local.position)
        surface.restAttitude = (q * ship.attitude).normalized.vector
        surface.assist = nil
        ship.angularVelocity = .zero; ship.throttle = 0
        liftOutput = .zero; properAcceleration = 0
        holdRest(ground)
        emit(.landed(ground.body.id))
    }
    private func holdRest(_ ground: GroundModel) {
        guard let rest = surface.rest, let a = surface.restAttitude else { return }
        let q = ground.body.orientation(at: time), p = q.act(rest)
        ship.local = StateVector(position: p, velocity: (ground.body.pole * (ground.body.spin.radians / Astro.day)).cross(p))
        ship.attitude = (q * simd_quatd(vector: a)).normalized
    }
    private func restStep(limit: Double, ground: GroundModel) -> Double {
        let h = min(limit, 60)
        rcsActivity = .zero; rotationActivity = .zero; usedThrottle = 0; properAcceleration = 0
        moveGear(seconds: h)
        if systems.rules.hasSystems, systems.damage.repairing != nil { surface.gearHealth = min(1, surface.gearHealth + h / 900) }
        finishStep(seconds: h)
        holdRest(ground)
        if input.translation.z > 0.5 { liftOff(ground) }
        return h
    }
    private func liftOff(_ ground: GroundModel) {
        surface.rest = nil; surface.restAttitude = nil; surface.settled = 0; surface.touching = false
        surface.assist = .takeOff
        emit(.liftOff(ground.body.id))
    }

    // MARK: Assists

    /// The acceleration the lift engines give, in km/s², and the attitude that goes with it.
    private func assistAcceleration(_ n: Near, density: Double, seconds h: Double) -> Vec3 {
        guard let assist = surface.assist else { return .zero }
        let body = n.ground.body, up = n.up, r = ship.local.position.length, gear = surface.gearDown ? Simulation.gearDepth / 1000 : Simulation.bellyDepth / 1000
        let climb = n.relative.dot(up), across = n.relative - up * climb, clear = n.clearance - gear
        var forward = ship.forward - up * ship.forward.dot(up)
        forward = forward.length < 0.05 ? levelAttitude(up: up).act(Vec3(1, 0, 0)) : forward.normalizedOrZero
        let port = up.cross(forward), airLimit = density > 0 ? sqrt(2 * 42_000 / density) / 1000 : .infinity
        var wish = Vec3.zero, rise = 0.0, orbiting = Vec3.zero

        /// Climb rate that holds a height while looking at the ground ahead.
        func hold(_ height: Double) -> Double {
            var lowest = clear
            if n.ground.field != nil, across.length > 0.004, clear < 30 {
                for t in [1.5, 4.0, 9.0] {
                    let p = (ship.local.position + across * t).normalizedOrZero
                    lowest = min(lowest, r - body.radius - n.ground.height(n.toFixed.act(p)) - gear)
                }
            }
            let miss = height - lowest
            return miss > 0 ? min(miss * 0.9, 0.35) : max(miss * 0.45, -sqrt(2 * 0.004 * max(clear, 0.001)) * 0.8, -airLimit)
        }

        switch assist {
        case .hover(var height):
            let lift = input.translation.z, giant = n.ground.floor != nil
            if lift != 0 {
                height += lift * (0.003 + 0.25 * abs(clear)) * h
                height = giant ? max(height, -n.ground.floor! * 0.8) : max(height, 0.004)
                surface.assist = .hover(height: height)
            }
            let ahead = (input.translation.x + input.rotation.y).clamped(-1, 1), aside = input.translation.y.clamped(-1, 1)
            let most = min((abs(clear) * 0.6).clamped(0.025, 1.5), airLimit, max(sqrt(body.mu / r), 0.03))
            wish = (forward * ahead + port * aside) * most
            rise = hold(height)
        case .takeOff:
            rise = min(0.012, 0.002 + clear * 0.4)
            if clear > 0.03 { surface.gearDown = false }
            if clear > 0.075 { surface.assist = .hover(height: 0.08) }
        case .land(let point):
            let site = n.toFixed.inverse.act(point.direction), off = site - up * site.dot(up), angle = atan2(off.length, site.dot(up)), far = angle * body.radius, way = off.normalizedOrZero
            if far > 0.25 {
                wish = way * min(sqrt(2 * 0.006 * max(far - 0.05, 0.001)), max(sqrt(body.mu / r), 0.06), airLimit)
                var goal = 0.25 + 0.8 * far
                // Fast ships brake in the upper air first, where the shield and not the engines takes the speed off.
                if let air = n.ground.air, across.length > 1 { goal = min(goal, max(1, air.scaleHeight * log(air.density * across.lengthSquared * 1e6 / 16_000))) }
                // Never climb towards the slope, only over hills.
                rise = goal < clear ? hold(goal) : max(0, hold(min(goal, 1)))
            } else {
                wish = way * min(far * 0.35, 0.03)
                if clear < 0.6 { surface.gearDown = true }
                let ready = far < 0.006 && across.length < 0.002 && surface.gearExtension > 0.4
                rise = ready ? -max(0.0008, min(0.2 * clear, 0.05)) : hold(max(min(clear, 0.2), 0.045))
            }
        case .ascend(let goal):
            let height = r - body.radius, speed = sqrt(body.mu / r), east = body.pole.cross(up).normalizedOrZero
            let along = across.length > 0.05 ? across.normalizedOrZero : (forward.dot(east) > -0.2 ? (forward + east).normalizedOrZero : forward)
            if clear > 0.03 { surface.gearDown = false }
            let start = TerrainNoise.smooth(0.2, 3, clear), slow = density > 0 ? sqrt(2 * 24_000 / density) / 1000 : .infinity
            // The ground's own turning is part of the orbital speed.
            orbiting = along * min(speed - n.spin.cross(ship.local.position).dot(along), slow) * start
            wish = orbiting
            rise = height < goal ? min(sqrt(2 * 0.003 * (goal - height)), 1.4, slow) : max((goal - height) * 0.01, -0.2)
            if abs(height - goal) < goal * 0.02 + 0.5, (wish - across).length < 0.003, abs(climb) < 0.02 {
                // Close the last metres per second at once, so the orbit is round.
                let tangent = (ship.local.velocity - up * ship.local.velocity.dot(up)).normalizedOrZero
                ship.local.velocity = tangent * speed
                surface.assist = nil
                self.hold = .prograde
                liftOutput = .zero
                emit(.orbitReached(body.id))
                return .zero
            }
        }

        var change = (wish + up * rise - n.relative) / 0.8
        if change.length > Simulation.assistLimit {
            // Keep the ship off the ground first, then deal with speed over it.
            let vertical = (change.dot(up)).clamped(-Simulation.assistLimit, Simulation.assistLimit * 1.6)
            let side = change - up * change.dot(up), room = Simulation.assistLimit
            change = up * vertical + (side.length > room ? side / side.length * room : side)
        }
        let inertial = ship.local.velocity - up * ship.local.velocity.dot(up)
        let pull = gravity(at: ship.local.position, bodies: ephemeris.states, reference: Catalog.position(of: ship.reference))
        var push = change - pull - up * (inertial.lengthSquared / r)
        if push.length > Simulation.liftLimit { push = push / push.length * Simulation.liftLimit }

        // The ship stays level, leaning a little into its own acceleration.
        let turn = simd_quatd(angle: -input.rotation.z * -0.6 * h, axis: up), lean = (change - up * change.dot(up)) / 0.05
        let fast = across.length > 0.15 && input.rotation.z == 0
        let heading = fast ? across.normalizedOrZero : turn.act(forward)
        let goal = simd_quatd.looking(along: heading - up * heading.dot(up), up: up + lean)
        ship.attitude = simd_slerp(ship.attitude, goal, min(1, 1.6 * h)).normalized
        ship.angularVelocity = .zero
        rotationActivity = .zero
        liftOutput = ship.attitude.inverse.act(push) / Simulation.liftLimit
        rcsActivity = ship.attitude.inverse.act(change) / Simulation.assistLimit * 0.6
        return push
    }

    // MARK: Commands

    func applySurface(_ command: ShipCommand) -> CommandOutcome {
        let ground = GroundModel.of(ship.reference)
        switch command {
        case .gear(let down):
            guard !surface.isLanded else { return .refused("The ship is standing on its gear.") }
            guard down != surface.gearDown else { break }
            surface.gearDown = down
            emit(.gearMoving(down: down))
        case .hover(let on):
            guard on else { if surface.assist != nil { surface.assist = nil; liftOutput = .zero; emit(.assistEnded) }; break }
            guard let ground, quickAltitude(ground) < max(ground.ceiling, 60), !surface.isLanded else { return .refused(surface.isLanded ? "Take off first." : "Hover works close to a planet or moon.") }
            guard transfer == nil else { return .refused("The autopilot has the drive.") }
            engage(.hover(height: max(near(ground).clearance - Simulation.gearDepth / 1000, 0.01)))
        case .land(let point):
            guard let ground, ground.field != nil else { return .refused("\(ship.reference.name) has no ground to land on.") }
            guard !surface.isLanded else { return .refused("The ship has already landed.") }
            guard transfer == nil else { return .refused("The autopilot has the drive.") }
            let n = near(ground)
            guard n.clearance < ground.body.radius * 1.5 + 400 else { return .refused("Fly closer first. Landing starts from a low orbit.") }
            var site: Vec3
            if let point { site = point.direction } else {
                // Aim past the distance it takes to stop.
                let across = n.relative - n.up * n.relative.dot(n.up), stop = across.lengthSquared / (2 * 0.006) + across.length * 4
                site = n.toFixed.act((n.up + across.normalizedOrZero * tan(min(stop / ground.body.radius, 1.4))).normalizedOrZero)
            }
            site = ground.landingSpot(near: site)
            plan(nil)
            engage(.land(SurfacePoint(site)))
        case .takeOff:
            guard surface.isLanded, let ground else { return .refused("The ship is not on the ground.") }
            guard ship.propellant > 0 else { return .refused("The tanks are empty. Refuel on Ship Engineering.") }
            liftOff(ground)
        case .ascend:
            guard let ground else { return .refused("There is no orbit to climb to here.") }
            guard transfer == nil else { return .refused("The autopilot has the drive.") }
            guard ship.propellant > 0 else { return .refused("The tanks are empty. Refuel on Ship Engineering.") }
            if surface.isLanded { liftOff(ground) }
            engage(.ascend(altitude: Simulation.lowOrbit(ground)))
        case .placeOver(let id, let point, let height):
            guard let ground = GroundModel.of(id) else { return .refused("\(id.name) has no ground to fly over.") }
            place(at: id, altitude: ground.ceiling + ground.body.radius)
            let q = ground.body.orientation(at: time), d = point.direction, up = q.act(d), p = up * (ground.body.radius + ground.height(d) + height + Simulation.gearDepth / 1000)
            let north = ground.body.pole - up * ground.body.pole.dot(up)
            ship.local = StateVector(position: p, velocity: (ground.body.pole * (ground.body.spin.radians / Astro.day)).cross(p))
            ship.attitude = .looking(along: north.length < 1e-6 ? up.anyPerpendicular : north, up: up)
            surface.assist = .hover(height: height)
            requestedWarp = 1
            clearContacts()
        case .placeOnGround(let id, let point, let heading):
            guard let ground = GroundModel.of(id), ground.field != nil else { return .refused("\(id.name) has no ground to land on.") }
            place(at: id, altitude: ground.ceiling + ground.body.radius)
            stand(on: ground, at: point.direction, heading: heading)
            requestedWarp = 1
            clearContacts()
        case .placeInRings(let id):
            guard let ring = Catalog.body(id).ring, ring.kind == .dense else { return .refused("\(id.name) has no thick rings.") }
            enterRings(of: Catalog.body(id))
            requestedWarp = 1
            clearContacts()
        default: break
        }
        return .applied
    }

    private func engage(_ assist: SurfaceAssist) {
        surface.assist = assist
        isPaused = false; ship.throttle = 0
        emit(.assistEngaged(assist.title))
    }

    /// A round orbit in the outer B ring on the sunlit side. It leans a little, so the ship crosses the ring plane twice on each lap.
    private func enterRings(of body: Body) {
        let r = 112_400.0, lift = 0.075, pole = body.pole, sun = (-ephemeris[body.id].position).normalizedOrZero, flat = (sun - pole * sun.dot(pole)).normalizedOrZero
        let side = pole.cross(flat), out = (flat * cos(1.05) + side * sin(1.05)).normalizedOrZero, along = pole.cross(out)
        place(at: body.id, altitude: r - body.radius)
        ship.local = StateVector(position: out * r + pole * (lift * (sun.dot(pole) < 0 ? -1 : 1)), velocity: along * sqrt(body.mu / r))
        ship.attitude = .looking(along: along, up: pole * (sun.dot(pole) < 0 ? -1 : 1))
    }

    /// A round orbit above the air and the mountains.
    static func lowOrbit(_ ground: GroundModel) -> Double { max((ground.air?.top ?? 0) * 1.35, ground.ceiling * 1.25, ground.body.radius * 0.05) }

    /// Stands the ship on its gear, flat on the ground under it.
    private func stand(on ground: GroundModel, at d: Vec3, heading: Double) {
        let body = ground.body, up = ground.normal(d, spacing: 14), east = Vec3(0, 0, 1).cross(d).normalizedOrZero, a = heading.radians
        let north = east == .zero ? Vec3(1, 0, 0) : d.cross(east), forward = cos(a) * north + sin(a) * (east == .zero ? Vec3(0, 1, 0) : east)
        let attitude = simd_quatd.looking(along: forward - up * forward.dot(up), up: up), sag = Simulation.gearSag * body.surfaceGravity / max(body.surfaceGravity, 1)
        var p = d * (body.radius + ground.height(d) + Simulation.gearDepth / 1000)
        for _ in 0..<4 {
            let gap = Simulation.gearFeet.map { f -> Double in let w = p + attitude.act(f) / 1000, r = w.length; return (r - body.radius - ground.height(w / r)) * 1000 }
            p -= d * ((gap.reduce(0, +) / 3 + sag) / 1000)
        }
        surface.gearDown = true; surface.gearExtension = 1; surface.assist = nil
        surface.rest = p; surface.restAttitude = attitude.vector; surface.touching = true
        holdRest(ground)
    }

    // MARK: Readings

    /// Works out what the instruments show. Called once for each frame.
    func updateReadings() {
        guard let ground = GroundModel.of(ship.reference), quickAltitude(ground) < max(ground.ceiling * 3, 400) || surface.isLanded else { if readings != SurfaceReadings() { readings = SurfaceReadings() }; return }
        let was = readings, n = near(ground), air = ground.air
        var s = SurfaceReadings()
        let low = surface.gearExtension > 0.5 ? Simulation.gearDepth : Simulation.bellyDepth
        s.clearance = max(0, n.clearance - low / 1000); s.ground = n.height
        if ground.floor != nil { s.clearance = n.clearance }
        s.verticalSpeed = n.relative.dot(n.up) * 1000
        let across = n.relative - n.up * n.relative.dot(n.up)
        s.groundSpeed = across.length * 1000
        s.airDensity = air?.density(at: n.airHeight) ?? 0; s.pressure = air?.pressure(at: n.airHeight) ?? 0
        if let air, s.airDensity > 0 {
            let speed = (ship.local.velocity - airVelocity(n)).length * 1000
            s.mach = speed / air.soundSpeed; s.dynamicPressure = 0.5 * s.airDensity * speed * speed / 1000
            s.heating = Aerodynamics.heating(density: s.airDensity, speed: speed, constant: air.heating)
        }
        let north = (ground.body.pole - n.up * ground.body.pole.dot(n.up)).normalizedOrZero, east = north.cross(n.up)
        func compass(_ v: Vec3) -> Double { let a = atan2(v.dot(east), v.dot(north)).degrees; return a < 0 ? a + 360 : a }
        s.heading = compass(ship.forward); s.course = across.length > 1e-4 ? compass(across) : s.heading
        s.pitch = asin(ship.forward.dot(n.up).clamped(-1, 1)).degrees
        let port = ship.attitude.act(Vec3(0, 1, 0)), level = n.up.cross(ship.forward).normalizedOrZero
        s.roll = atan2(port.dot(n.up), port.dot(level)).degrees
        s.point = SurfacePoint(n.fixed); s.lift = liftOutput.length; s.liftDirection = liftOutput
        s.normal = n.up
        if let field = ground.field, n.clearance < 3 {
            let normal = ground.normal(n.fixed, spacing: 14)
            s.normal = n.toFixed.inverse.act(normal); s.slope = acos(normal.dot(n.fixed).clamped(-1, 1)).degrees; s.isOverSea = field.sample(n.fixed).isSea
        }
        s.regime = surface.isLanded ? .landed : s.airDensity > 1e-7 ? .atmosphere : quickAltitude(ground) < ground.ceiling ? .nearGround : .space
        readings = s
        if s.airDensity > 1e-7, was.airDensity <= 1e-7, !surface.isLanded { emit(.enteredAtmosphere(ship.reference)) }
        if s.airDensity <= 1e-7, was.airDensity > 1e-7 { emit(.leftAtmosphere(ship.reference)) }
        if systems.rules.hasSystems, s.dynamicPressure > Aerodynamics.pressureLimit, was.dynamicPressure <= Aerodynamics.pressureLimit { emit(.airframeStress) }
    }
}
