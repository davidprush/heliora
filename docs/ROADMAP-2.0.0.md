# Heliora roadmap

Current release, Jan 2, 2027: **1.16.0 build 31** adds adaptive graphics tiers, guided exploration expeditions, and Photo Mode. See the [Changelog](../CHANGELOG.md) and [tests for the next version](NEXT_VERSION_TESTS.md).

Status, Dec 27, 2026: all three phases of the **Simulation Enhancement Track are built**, and so are the astrodynamics tools of 1.4.0, the precision perturbations of 1.5.0, the real sky of 1.6.0, the light, materials and effects of 1.7.0, the volumetric clouds, live particles and trip sweeps of 1.8.0, and the entries, erupting moons, aerobraking and working flight deck of 1.9.0, which await their desk test. The 2.0.0 game (combat, co-op and the Dyson campaign) is **parked** after Milestone 1 as a low-priority, long-term option.

## 0. Direction: the simulator comes first

On Dec 25, 2026, David P. Rush approved the Simulation Enhancement Plan. Heliora is to be judged on orbital physics, light, scale and visual fidelity. The game design in Sections 1 to 9 is kept in full, because it may be picked up again, but nothing in it is next.

On Dec 26, 2026, the direction was confirmed: Heliora is a space simulator first. Combat and co-op stay parked, unregistered and out of sight in Free Flight.

### The three phases
Each phase ends in its own checked DMG and a desk test. Ground, skies and rings moved ahead on Dec 25, 2026, and tours moved ahead on Dec 26, 2026. Astrodynamics tools followed in 1.4.0, precision perturbations in 1.5.0, the real sky in 1.6.0, the photorealistic ship, planets and effects in 1.7.0, the Metal and MLX showcase in 1.8.0, and entries, dynamic worlds and the glass cockpit in 1.9.0.

| Phase | Content | Done when |
| --- | --- | --- |
| **Sim 1. Light and an expanded Solar System** (built, awaiting its desk test) | Free Flight by default. Ceres, Vesta, 1P/Halley, 2P/Encke, 67P/Churyumov–Gerasimenko and seven Lagrange points. Eclipses with umbra and penumbra, soft ring shadows, plumes and auroras. The optical telescope and the events list | Free Flight shows no combat clutter, the new bodies can be visited, a predicted eclipse is visible on the shadowed body at the predicted time, and the M1 frame budget holds |
| **Sim 2. Real ground, skies and rings** (1.2.0, built, awaiting its desk test) | Measured heights for Earth, Mars and the Moon and made ground elsewhere, landings, hover and low flight, 74 landmarks, the surface camera, air drag and entry heating, layered skies, volumetric clouds, entry glow, flattened giants, Saturn's rings down to single lumps of ice, Jupiter's backlit rings, wind and entry sound | The ship lands and stays put, a landing replays identically, and every scene holds 60 frames a second at 2560×1600 on an M1 |
| **Sim 3. Tours, showcase and science overlays** (1.3.0, completed, awaiting its desk test) | Showcase Mode: nine stops in about eleven minutes, with captions, live figures, pause, stepping, loop and exit. Seven presets: Earth–Moon eclipse, Saturn ring shadow, Galilean resonance, Mars transfer window, Earth–Sun Lagrange points, Himalayan skim and Kraken Mare. Overlays for orbital elements, shadows, Lagrange points and scale | The tour runs unattended and can loop, every preset loads, leaving either returns the crew's flight unchanged, and every tour stop and preset holds 60 frames a second at 2560×1600 on an M1 |
| **Astrodynamics** (1.4.0, built, awaiting its desk test) | 3D burn handles with a map camera, porkchop plots, six gravity-assist routes, Hohmann against torch, full orbital elements and ground track, docking with three fictional stations, flyby probes | A porkchop choice flies the matching Lambert transfer, a gravity assist can be planned and flown, a docking succeeds, and recordings still replay identically |
| **Precision perturbations** (1.5.0, completed, awaiting its desk test) | The J2 pull of flattened bodies along their real poles, optional sunlight pressure with shadow cut-off, both for the ship, probes and planned paths. Presets for a Sun-synchronous orbit, a Molniya orbit and a solar sail. The Forces overlay, with switches and surface values that are remembered | Flown drift matches theory for the Sun-synchronous and Molniya orbits, a probe drifts visibly in sunlight, recordings replay identically, and every view holds 60 frames a second at 2560×1600 on an M1 |
| **Real sky and observatory** (1.6.0, completed, awaiting its desk test) | 15,341 real stars to magnitude 7, the Milky Way at its galactic place, 88 constellations, equatorial and ecliptic grids, 43 deep-sky objects for the ship's telescope, and three observatory presets. Sky switches that are remembered | Ten reference objects stand within 0.05° of their J2000 places, every switch and preset works and returns the flight unchanged, recordings replay identically, and every view holds 60 frames a second at 2560×1600 on an M1 |
| **Photorealistic ship, planets and effects** (1.7.0, completed, awaiting its desk test) | Hull materials with brushed titanium and heat tiles, light from worlds on the ship, soft self-shadows, layered air, cloud shadows, close relief, shock diamonds, thruster puffs from the right ports, entry shock and ion trail, solar glare and a filmic curve | Bounce light, cloud and ring shadows, plume, thrusters and entry gas show in Retina renders, older recordings replay identically, and every view holds 60 frames a second at 2560×1600 on an M1 |
| **Metal and MLX showcase** (1.8.0, completed, awaiting its desk test) | Clouds followed step by step with reprojection, 12,288 ring lumps, a fourth shadow map, small craters and larger boulders, a 3D flight deck with live screens, MLX particles and launch window sweeps with a Swift fallback, a readings panel, and four showcase scenes | Live MLX runs on an M1 and agrees with the Swift solver, older recordings replay identically, and every view holds 60 frames a second at 2560×1600 on an M1 |
| **Entry, dynamic worlds and the glass cockpit** (1.9.0, completed, awaiting its desk test) | Entries at four worlds with their readings, auroras that follow a solar wind, grains over the vents of Io and Enceladus, an aerobraking solver on MLX with a Swift fallback, trips over two passes, five pages on the flight deck's screens, walks and rover drives, surface readings, blurred glass panels, and sound that is off until chosen | The MLX solvers agree with the Swift ones, a planned arrival is caught by the air when flown, older recordings replay identically, and every view holds 60 frames a second at 2560×1600 on an M1 |

### Defaults, locked Dec 25, 2026

| # | Question | Decision |
| --- | --- | --- |
| S1 | Where does the track start? | From Milestone 1, with new flights in Free Flight. Its physics and recordings stay, and combat clutter stays off |
| S2 | How is the work split? | The three phases above, each with a checked DMG. Astrodynamics was picked up and followed in 1.4.0 |
| S3 | What joins the catalog first? | Ceres, Vesta, Halley and a few periodic comets, and the Lagrange points. The 21 moons stay |
| S4 | How far does gravity go in Sim 1? | The third-body fourth-order Runge–Kutta model stays as it is. Drag and entry heating belong to Sim 2, J2 and optional radiation pressure followed in 1.5.0 |
| S5 | What is the Showcase Tour? | About eleven minutes, unattended, exploration only: Sol, Earth and Earthrise, Mars, the asteroid belt and Lagrange points, Jupiter, Saturn's rings, Enceladus and Titan, the ice giants, and Pluto with Halley |
| S6 | What happens to combat and co-op? | Parked, not deleted. `Staging200` stays compiled, unregistered and invisible in Free Flight |

### What parking means

- `Sources/HelioraCore/Staging200/` still compiles, and its tests still run.
- No extension is registered. Free Flight has no contacts, drones, weapon readouts, warnings, beacons or combat keys, and tests check this.
- Full Systems and Hardcore Sim remain a choice in Settings, so the work of Milestone 1 can still be flown.
- Milestones 2 to 7 have no dates. Picking them up again takes a new decision recorded on this page.

---

# Parked: the 2.0.0 game

Everything below was approved on Dec 25, 2026, before the change of direction. It is kept as the long-term option.

## 1. From simulator to game

1.0.0 is a simulator: real distances, real gravity and one honest ship. 2.0.0 puts a reason to fly on top of it. Two people crew ISV Meridian, build a Dyson swarm around the Sun, and defend it with physics that a physicist can watch without wincing.

Four rules carry over:

1. **One physics engine.** Combat, freight and beams use the 1.0.0 flight model. No system gets its own version of motion.
2. **Heat is the real enemy.** Every weapon, engine and beam makes waste heat. Radiators decide who can keep fighting.
3. **The simulator stays whole.** Free flight without any game systems remains a menu choice.
4. **No language model.** AURELIA-9 is scored array mathematics. It works offline and gives the same answer for the same input.

The change is additive. Game systems register as extensions, see events, and answer with commands. They cannot write to the ship's state directly, so a 1.0.0 save opens in 2.0.0.

## 2. Combat

### Opponents

| Archetype | Behaviour | Weakness | First seen |
| --- | --- | --- | --- |
| Drift Mines | Cold and silent on crossing orbits | Predictable paths | Milestone 2 |
| Skiffs | Fast raiders in groups of three to six | Small radiators, short fights | Milestone 2 |
| Lancers | Long-range beam ships that hold distance | Bright when firing | Milestone 3 |
| Carriers | Launch missiles and Skiffs, burn early | Heavy, slow to turn away | Milestone 3 |
| The Eclipse | One ship that attacks the swarm's relays | Needs both stations to beat | Campaign finale |

### An engagement

Fights are about closing speed, not dogfights. A typical one runs like this:

1. **Detect.** Passive infrared sees a torch across the inner system, and a coasting cold ship only at short range.
2. **Track.** Each sighting has an uncertainty that grows with time. Active radar shrinks it and gives you away.
3. **Commit.** The planner shows the burn that meets the target at the speed you choose. A fast pass is safer and gives fewer shots.
4. **Pass.** Time warp drops to 1×. The firing window lasts from ten seconds to a few minutes.
5. **Recover.** Dump heat, repair, and decide whether to brake for another pass.

### Weapons

| Weapon | Best at | Limit | Status in 1.0.0 |
| --- | --- | --- | --- |
| Spinal railgun, 60 km/s | Damage at medium range | Whole ship must aim, 12 s reload | Mount staged |
| Dorsal laser | Instant hits on sensors and radiators | More heat than damage, spreads with range | Mount staged |
| Ventral point defence | Missiles and shells | Short range | Mount staged |
| Missiles | Fire and turn away, saturation | Limited stock, visible when burning | Type staged |
| Kinetic scatter | Closing the space around a target | Useless once the target turns | Type staged |

Damage is a rate against a real area, at a real distance. Laser spot size follows diffraction. Shell energy follows closing speed, so a fast pass hits both sides harder.

### Stealth and heat

A ship's infrared brightness is its radiator output. Folding the radiators hides the ship and starts a countdown: heat then builds in the hull. At 100% load the drive and the weapons shut down. Planets and moons block sight, and the Sun blinds sensors pointed near it.

### Damage

Damage is by compartment: canopy, reactor, nozzle, tanks, six radiator panels, four thruster clusters and three mounts. A lost panel lowers the heat limit. A lost cluster makes the ship turn unevenly. Losing the ship returns the crew to the last port with the cargo gone, not to a title screen.

### AURELIA-9

The tactical core reads tracks, heat and Δv, then ranks actions: engage, evade, cool down, withdraw or hold. Each suggestion carries one plain sentence and a confidence value.

- It evaluates several thousand candidate burns and shots as one batch, on the GPU through MLX or on the CPU.
- It advises. It fires nothing unless the crew hands it the ventral mount for point defence.
- Difficulty limits how many options it studies. It never gets hidden information.

## 3. The Dyson foundry

### Five stages

| Stage | Name | Collectors | What changes in the sky |
| --- | --- | --- | --- |
| 1 | Survey and collector seed | 240 | Five faint rings of beacons, already in 1.0.0 |
| 2 | Mercury material lift | 4,000 | Mass-driver sparks from Mercury, first bright collectors |
| 3 | Swarm ring fabrication | 60,000 | Rings become bands that glint in turn |
| 4 | Power relay closure | 900,000 | Beams link relays, sunlight on the planets dims slightly |
| 5 | Defended shell completion | 12,000,000 | A lattice with gaps, lit from inside |

Counts above about 60,000 are drawn as density, not as separate objects.

### Supply chain

```
Mercury regolith ─ smelter ─ metal, silicon ─┐
Main belt ─ metal, volatiles ────────────────┼─ collector yard ─ mass driver ─ swarm ring
Jupiter, Saturn ─ deuterium, helium-3 ───────┘                                    │
                    torch fuel ◄── relay ◄── beamed power ◄───────────────────────┘
```

- **Mass drivers** throw freight on real transfer orbits. A shipment to Venus takes months, and it can be escorted, robbed or lost.
- **Beamed power** speeds up smelters, charges the spinal mount and can push light freight. A beam needs a clear line of sight.
- **Economy.** Energy is the currency. It buys yards, upgrades and defences. A closed loop with no shop and no real money.
- **Pace.** The foundry works while time warp runs, so waiting for freight is a decision, not a chore. Nothing happens while the app is closed.

## 4. Father-and-son play and progression

### Modes

| Mode | For | Help given |
| --- | --- | --- |
| Guided Co-Op | A first evening together | Autopilot flies, prompts name the next step, no ship loss |
| Tactical Commander | The main game | Autopilot on request, full combat and foundry |
| Hardcore Sim | People who read the orbit card | No autopilot, permanent damage, signals at the speed of light |

### Stations

| Station | Controls |
| --- | --- |
| Pilot | Attitude, throttle, time warp |
| Tactical | Target, weapons, burn plan |
| Engineering | Radiators, power routing, refuelling |

With two players, Tactical and Engineering share one seat. Time warp above 1× needs both to agree. Either player can hand over a station mid-flight.

- **One Mac.** Two controllers, or a controller beside the keyboard, with one shared view.
- **Two Macs on one network.** Each player has a full window. Six-character match code, encrypted connection, no account and no server.

### Showcase Demo

A twelve-minute guided flight. It starts with one key from the menu, needs no knowledge, resets itself, and can run unattended. Scenes: Earth at night, a torch flip, Saturn's rings, stage 4 of the swarm, one engagement.

### Campaign

Twelve missions in four acts, each 15 to 25 minutes:

1. **First light.** Learn the ship, place the first beacons.
2. **Iron from Mercury.** Freight, mining, the first raids.
3. **The long dark.** Jupiter's fuel, Lancers, a Carrier.
4. **Dawn.** Close the relays and face the Eclipse.

Upgrades are trades, not straight gains. Larger radiators are easier to see. A denser reactor pushes harder and runs hotter.

## 5. What 1.0.0 already contains

All paths are under `Sources/HelioraCore/Staging200/`. Each interface is compiled and tested in `Tests/HelioraTests/StagingTests.swift`. Milestone 1 put combat, sensor tracks, the baseline advisor and crew commands to work. The foundry, missions and two-Mac play still wait for their milestones.

| File | Types | 2.0.0 use |
| --- | --- | --- |
| `ExtensionHost.swift` | `SimulationExtension`, `ExtensionCommand` (`setTarget`, `post`, `applyImpulse`, `addHeat`, `damage`, `spawn`, `remove`, `command`), `ExtensionHost` | The door every game system enters by. Live now: `Simulation.extensions` is stepped in `Simulation.advance(by:)` and sees every `SimulationEvent` |
| `Combat.swift` | `CombatEntity`, `Allegiance`, `WeaponMount`, `WeaponKind`, `SensorTrack`, `ImpactReport`, `FiringSolution`, `EngagementResolver`, `BallisticResolver` | Opponents adopt `CombatEntity`. New weapon physics adopts `EngagementResolver`. `WeaponMount.stagedMounts` is shown on Ship Engineering now |
| `DysonSwarm.swift` | `DysonStage`, `SwarmResource`, `FoundryRole`, `FoundryNode`, `ResourceLedger`, `SwarmTelemetry`, `SwarmTelemetryProvider`, `SurveyBeacons` | A foundry replaces `SurveyBeacons` behind `SwarmTelemetryProvider`. The renderer draws whatever `orbits` it returns |
| `TacticalAdvisor.swift` | `TacticalSituation`, `TacticalAction`, `TacticalRecommendation`, `TacticalAdvisorProtocol`, `BaselineAdvisor` | AURELIA-9 adopts `TacticalAdvisorProtocol`. `BaselineAdvisor` stays as its reference and fallback |
| `Missions.swift` | `PlayMode`, `MissionObjective`, `MissionContract`, `Progress`, `ProgressionStore`, `FileProgressionStore` | Campaign, modes and saves |
| `Coop.swift` | `CrewRole`, `CrewControl`, `CrewCommand`, `CoopError`, `CoopSessionProtocol`, `LocalCoopSession` | A network session adopts `CoopSessionProtocol` and keeps the same rules for stations and ordering |

Useful outside that folder: `ComputeBackend` in `Compute/ComputeBackend.swift` for batched candidate scoring, `TransferPlanner` in `Flight/Maneuver.swift` for freight and intercepts, and `SavedFlight` in `Flight/Simulation.swift` for the shared state two Macs compare.

Closed in milestone 1:

- `ExtensionCommand` has cases for heat, damage, spawned objects and ship commands.
- `CombatEntity` takes damage by compartment.

Still open, for milestone 3:

- `ComputeBackend` covers orbits and point gravity. Candidate scoring needs one new call on both the CPU and the MLX side, with a parity test.

## 6. Milestones

Milestone 1 is built. Milestones 2 to 7 are parked (Section 0).

Each milestone ends in a DMG that plays, a full test run and a desk test. The next one starts after that desk test passes.

| Milestone | Content | Done when |
| --- | --- | --- |
| 1. Foundations (built) | New commands, heat and damage by compartment, sensor tracks on the HUD | A test target can be tracked, hit and disabled, with identical results on repeat |
| 2. First contact (parked) | Mines, Skiffs, three weapon mounts, pass-based encounters, Tactical station on one Mac | Two people win a Skiff encounter on one Mac |
| 3. AURELIA-9 (parked) | Batched scoring, spoken reasons in text, Lancers and Carriers | It beats `BaselineAdvisor` on a fixed set of 200 encounters, and CPU and GPU agree |
| 4. Foundry (parked) | Nodes, freight, stages 1 to 3 with visuals | A swarm grows from stage 1 to stage 3 in one save |
| 5. Two Macs (parked) | Encrypted LAN session, station handover, reconnect | A 30-minute session survives a dropped connection |
| 6. Campaign (parked) | Twelve missions, stages 4 and 5, upgrades, modes, Showcase Demo | The campaign finishes in all three modes, and the demo runs ten times unattended |
| 7. Release (parked) | Balance, polish, documentation | Every budget below is met |

## 7. Performance budgets

| Item | Budget |
| --- | --- |
| Frame rate, M1 | 60 a second at 2560×1600, balanced quality, 95th percentile under 16.7 ms |
| Frame rate, M2, M3 and M4 | 60 a second at display resolution, high quality. 120 on M3 Pro and above where the display allows |
| Simulation step | Under 2 ms on M1 with 24 combatants and 200 shells |
| AURELIA-9 | An answer within 50 ms on the GPU, 250 ms on the CPU, never on the main thread |
| Swarm at stage 5 | Under 2.5 ms of GPU time on M1 |
| Memory | Under 1.5 GB for the app. Build machine swap under 2 GB |
| Network | Under 64 KB a second. Playable at 80 ms delay |
| Download | Under 150 MB |

`--benchmark-metal` gains one scene for each new system. A simulation phase or milestone that misses the M1 frame budget is not finished.

## 8. Testing

- **Determinism.** A recorded encounter replays to the same result on the CPU solver. This also protects co-op, where both Macs must agree.
- **Physics.** Energy, momentum, heat and propellant balance in every encounter test.
- **Balance.** Scripted crews play 1,000 encounters for each change and report win rate, heat and Δv.
- **Parity.** CPU and MLX scores agree within a set tolerance. GPU tests run only when requested and never on a CPU-only build machine.
- **Co-op.** Tests with delay, loss, reordering and two players grabbing one control.
- **Rendering.** Every shader compiles, every stage renders, screenshots are compared and looked at.
- **People.** The first Guided Co-Op mission is tested with someone who has never seen the app.

## 9. Decisions, locked Dec 25, 2026

David P. Rush accepted all ten recommendations. They are settled for the parked 2.0.0 game, and changing one means revising this page first.

| # | Question | Decision | Alternative not taken |
| --- | --- | --- | --- |
| 1 | How do fights feel? | Short, fast passes with planning between them | Slower, closer combat at reduced speeds, less real and more arcade |
| 2 | Order of work | Combat before the foundry | Foundry first, a calmer game that shows well sooner |
| 3 | Co-op first on | One Mac, then two Macs | Two Macs first |
| 4 | Losing the ship | Back to the last port, cargo lost | Permanent loss in every mode |
| 5 | May AURELIA-9 shoot? | Only point defence, when the crew allows it | Never, or any weapon |
| 6 | Opponents | Unknown machines, no visible crews | A human rival faction |
| 7 | Violence | Ships and machines only, suitable for a younger co-pilot | More graphic damage |
| 8 | Foundry while the app is closed | Paused | Continues, with a report at launch |
| 9 | Speed of light delay | Hardcore Sim only | Every mode |
| 10 | Showcase Demo | Twelve minutes, unattended | Five minutes, presenter-led |

Reopening decision 1, 2 or 6 would change the milestone plan. The others would not.
