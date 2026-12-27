# Heliora

A native Solar System flight simulator for Apple Silicon Macs, set in the year 2549 and written in Swift, SwiftUI and Metal.

![Photo / Cinema Mode at 2.39:1 beside Saturn and its rings](docs/screenshots/v112/v112-02b-cinema-mode-saturn-dark.png)

- **Assemble orbital stations & conduct zero-G EVA.** Build modular stations in orbit (habitat ring, solar wings, docking node, radiator truss, comms dish, cargo bay) with real mass/power/thermal budgets, deploy a 6-DOF zero-G EVA astronaut with retractable safety tether and suit telemetry, and solve multi-burn Clohessy-Wiltshire orbital rendezvous transfers on MLX GPU.
- **Build surface outposts across four worlds.** Construct persistent solar-array, dome-habitat, science-lab, landing-pad, and comms-relay outposts on **Luna**, **Mars**, **Titan**, and **Europa** (with backlit cryovolcanic plumes), navigate with an MLX GPU terrain-aware A* rover pathfinder, and receive adaptive exploration directives.
- **Launch the Guided Autopilot Showcase Tour & Photo / Cinema Mode.** Run a deterministic 5-chapter Apple Silicon Showcase tour (*Comet C/2549 Heliora*, *Saturn Rings & Cassini Eclipse*, *Titan Atmospheric Entry*, *Meridian Station & Zero-G EVA*, *Europa & Mars Surface Outpost*), toggle **Photo / Cinema Mode** with camera presets, exposure, radial depth-of-field, vignette, 2.39:1 letterbox, and clean HUD, and inspect real-time GPU & MLX metrics in the **Metal & MLX Telemetry Lab**.
- **Explore deep-space phenomena.** Fly alongside active **Comet C/2549 Heliora** (cyan-blue anti-solar ion tail + curved golden dust tail), backlit **Enceladus** south-polar cryovolcanic plumes, **Io** volcanic jets, and instanced tumbling asteroid-belt survey waypoints.
- **Scan worlds live on MLX GPU.** Run the 64-band `0.40–4.20 µm` **MLX Spectral & Anomaly Scanner** (`H₂O`, `CH₄`, `SiO₂`, `Fe–Ni`, `CHON`), **MLX Aerobraking Corridor** solver, and **Metal + MLX Telemetry** drawer directly on the Flight HUD.
- **Rove across four worlds.** Deploy the articulated 6-wheel rover on **Luna** (*Mare Tranquillitatis*), **Mars** (*Jezero Ridge*), **Titan** (*Kraken Mare Shore*), or **Europa** (*Conamara Chaos*) with core-sample drilling, elevation profiles, science beacons, and orbital relay telemetry.
- **Dock across the system.** Seven procedural 2549 orbital stations orbit Earth, the Moon, Mars, Phobos, Ceres, Europa and Titan with rotating centrifuge rings, docking collars and ambient civilian traffic on Keplerian arcs.
- **Plan multi-hop missions on MLX.** Solve multi-leg interplanetary itineraries with gravity-assist savings, fuel budgets and one-click autopilot burn execution with instant manual override.
- **Drive the 3D surface rover.** Deploy a visible 6-wheel articulated rover beside the landed ship with terrain-following suspension, dust plumes, headlights, chase/mast cameras and deployable science beacons.
- **See eclipses and solar storms.** Real-time eclipses throw a world's shadow across rings and moons, and coronal mass ejections arc off the Sun.
- **Launch curated showcases.** Pick any of six one-click Showcase Director presets (*2549 Grand Tour*, *Saturn Ring Eclipse*, *Earth Re-entry & Aurora*, *Jupiter–Io Shadow Transit*, *Orbital Station Docking*, *Mars Surface Rover*) with instant manual takeover.
- **Take the tour.** One click starts an eleven-minute guided flight from Sol to Pluto, with captions and live figures.
- **Look up.** 15,341 real stars at their places, brightness and colour, the Milky Way with its dark rift, and all 88 constellations.
- **Turn the telescope to deep space.** 43 galaxies, nebulae and star clusters, from Andromeda to the Orion Nebula, each with its position, size, brightness and distance.
- **Open a scene.** Twenty-four presets show an eclipse, Saturn's ring shadow, a Mars transfer window, a solar sail, Andromeda by telescope and more.
- **See the science.** Overlays draw orbits, shadow cones, Lagrange points, scale and small forces over the view, in light or dark.
- **Fly ISV Meridian.** Six degrees of freedom, real gravity, a fusion torch with a 1,497 km/s budget, and radiators that glow as they load up.
- **See light behave.** Brushed titanium and dark heat tiles pick up earthshine, the ochre of Mars and the amber of Jupiter. Shadows sharpen near what casts them, and the torch stands in shock diamonds.
- **Dive through clouds.** Cumulus has real depth. Light is followed into it step by step, so clouds shade themselves and shine at their edges, and you can fly in at the top and out underneath.
- **Fall from orbit.** Entries at Earth, Mars, Titan and Venus show the shock, the plasma and the heat, with Mach number and dynamic pressure beside them.
- **Brake in the air.** The planner solves 12,288 arrivals at once and shows the safe corridor. One press flies the one you pick.
- **Sit on the flight deck.** The cockpit camera shows a modelled canopy with glass that reflects, and three live screens. Click one to turn its page: orbit, attitude, propulsion, heat and air, or MLX readings.
- **Step outside.** Walk or drive over the ground where you have landed, with local gravity, temperature, pressure and height of the Sun.
- **Search a whole launch window.** Live Sweep tries thousands of departure and arrival dates together, and the plot follows your sliders.
- **Watch the machine work.** A panel shows frame time, each Metal pass, MLX particles and sweeps, and memory in use.
- **Land.** Stand on the Moon, Mars, Earth or any world with solid ground. Heights for those three come from NASA and NOAA surveys, and 74 landmarks are a click away.
- **Fly through air.** Skies change colour with height and Sun, clouds have depth, and a fast entry wraps the ship in glowing gas.
- **Drift among the rings.** Saturn's bands sit at their real distances. Fly in and they break up into 12,288 tumbling lumps of ice, each on its own path.
- **Go anywhere.** Sol, eight planets, Pluto, Ceres, Vesta, 21 moons and three periodic comets, at true size and true distance. Seven Lagrange points are marked. The torch reaches Mars in about two weeks of simulated time.
- **Watch an eclipse.** Shadows fall where the geometry puts them: a copper-red Moon, the Moon's shadow on Earth, Io's dot on Jupiter.
- **Look closer.** A one-metre telescope shows the target live, with its light time, apparent width and phase angle.
- **Find the next event.** Eclipses, transits, oppositions and perihelia are predicted. Jump to one, or let Heliora fly you to a good seat.
- **Chase a comet.** Halley, Encke and 67P grow a blue ion tail and a curved dust tail as they near the Sun.
- **See worlds at work.** Io throws ash 300 km high, Enceladus sprays ice, and auroras on five planets answer to the solar wind.
- **Plan like a navigator.** Read a porkchop plot, click a date, and the ship flies that Lambert transfer. Or pull a burn into shape with arrows on the map.
- **Borrow speed from a planet.** Six gravity-assist routes can be planned and flown, with what each one saves.
- **Compare.** A slow Hohmann transfer and the fusion torch, side by side.
- **Follow your orbit.** All the orbital elements, and the ground track on a flat map and on the globe.
- **Feel the small forces.** Flattened planets turn orbits, and sunlight pushes on ships and probes if you switch it on. Run 30 days ahead and watch the orbit move.
- **Dock.** Three stations wait at Earth, the Moon and Mars. Bring the ship in by hand or let the autopilot do it.
- **Send a probe.** Release up to eight. Each flies its own path and reports back.
- **Skip the waiting.** Time warp runs from 1× to 100,000× and slows by itself near planets and burns.
- **An Earth worth visiting.** NASA imagery, crisp coastlines, city lights at night and a thin blue atmosphere on the limb.
- **Sound made live, when you want it.** Off until you switch it on. Hear the torch through the hull and the roar of an entry, or choose realistic vacuum.
- **Keyboard, mouse or controller.** Xbox, PlayStation and MFi controllers connect while you fly.
- **Private.** No accounts, no network access and no analytics.


## Heliora 1.12.0

Orbital Frontier, surface outposts and the Apple Silicon showcase, built on the 1.11.0 deep-space systems: modular orbital station assembly with a zero-G EVA suit and tether, an MLX orbital rendezvous solver, surface outposts and the rover on Luna, Mars, Titan and Europa, the Autopilot Showcase Tour, Photo / Cinema Mode at 2.39:1, and the Metal & MLX Telemetry Lab.

| Photo / Cinema Mode, 2.39:1 | Europa surface outpost and rover |
| --- | --- |
| ![Photo / Cinema Mode at 2.39:1 beside Saturn and its rings](docs/screenshots/v112/v112-02b-cinema-mode-saturn-dark.png) | ![The surface outpost and articulated rover at Conamara Chaos on Europa](docs/screenshots/v112/v112-04-europa-outpost-rover-dark.png) |
| **Zero-G EVA and orbital rendezvous** | **Orbital station and Metal & MLX Telemetry Lab** |
| ![A tethered astronaut on a zero-G EVA beside Meridian Orbital Dock](docs/screenshots/v112/v112-05-zero-g-eva-rendezvous-dark.png) | ![The rendezvous approach to Meridian Orbital Dock with the Telemetry Lab](docs/screenshots/v112/v112-03-telemetry-lab-station-dark.png) |
| **Autopilot Showcase Tour** | **Photo / Cinema Mode, light mode** |
| ![The Autopilot Showcase Tour beside Comet C/2549 Heliora](docs/screenshots/v112/v112-01-showcase-tour-comet-dark.png) | ![Photo / Cinema Mode at 2.39:1 beside Saturn, light mode](docs/screenshots/v112/v112-02b-cinema-mode-saturn-light.png) |

From 1.11.0:

## Heliora 1.11.0

Deep Space Mastery and the Apple Silicon showcase, built on the 1.10.0 living Solar System: an active dual-tail comet, backlit Enceladus plumes, a docking alignment camera with the 3D Navball, the MLX spectral scanner and aerobraking corridor, and articulated rovers on Luna, Mars and Titan.

| Comet C/2549 dual tails | Enceladus plumes |
| --- | --- |
| ![Comet C/2549 Heliora with its cyan ion tail and golden dust tail](docs/screenshots/v111/v111-01-comet-dual-tail-dark.png) | ![Backlit south-polar ice plumes of Enceladus](docs/screenshots/v111/v111-02-enceladus-plumes-dark.png) |
| **Docking alignment camera** | **Titan surface rover** |
| ![Docking alignment camera lined up with Meridian Orbital Dock](docs/screenshots/v111/v111-03-docking-cam-dark.png) | ![The articulated rover on Titan beside the landed ship](docs/screenshots/v111/v111-04-titan-rover-dark.png) |
| **MLX spectral scanner and aerobrake corridor** | **Showcase Director** |
| ![The MLX spectral scanner and aerobraking corridor over Mars](docs/screenshots/v111/v111-05-mlx-spectral-aerobrake-dark.png) | ![Saturn eclipse with the expanded Showcase Director](docs/screenshots/v111/v111-06-showcase-director-dark.png) |

Every picture is in [docs/screenshots](docs/screenshots). Those in [v112](docs/screenshots/v112) show this version.

## Install

Requires macOS 15 or later on Apple Silicon.

1. Open the DMG and drag Heliora to Applications.
2. The app is signed ad hoc, not notarized. If macOS blocks the first launch, open System Settings, Privacy & Security, and choose Open Anyway.

## Fly

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Pitch and yaw | `W` `S`, `A` `D` | Left stick |
| Roll | `Q` `E` | Click and hold the left stick, then push it sideways |
| Throttle | `⇧` up, `⌃` down, `Z` full, `X` cut | RT up, LT down, B cut |
| SAS | `Space` | A |
| Next target | `Tab` | D-pad |
| Time warp | `,` and `.` | LB and RB |
| Camera | Drag, scroll, `C` | Right stick, Y |
| Telescope power | Scroll on its picture, or `−` and `+` beside it | |
| Execute burn | `N` | X |
| Torch to the target | `T` | |
| Gear, hover, land | `Y`, `M`, `8` | |
| Turn the page of a flight deck screen | Click it, or `[` left, `=` middle, `]` right | Hold the left stick in, then X, Y or B |
| Go outside or back in | `;` | Hold the left stick in, then A |
| Sound on or off | `` ` `` | |
| Metal and MLX readings | `⇧⌘G` or the backslash key | |
| Pause | `P` | Menu |
| Start or stop the showcase | `⇧⌘S` | |
| Tour: pause, step, leave | `P`, `←` `→`, `Esc` | |
| Presets | `⌥⌘1` to `⌥⌘9`, `⌥⌘0` for the first ten; all are in the Explore menu | |

New to it? Press `Tab` until the target is the one you want, then `T`. The autopilot does the rest.

To land, open the **Surface** tab on the Flight Deck, pick a place, press **Go there**, then **Land here**. **Climb to orbit** takes you back up. For Saturn's ring ice, choose Saturn there and press **Fly among the ring ice**.

For a guided start, press **Showcase** at the top left, or pick a scene from **Presets**. Both leave your flight as it was. **Fly from here** takes the ship to what you are looking at.

To fly a planned trip, open **Maneuver Planner**, choose **Porkchop Plot** or **Gravity Assist**, and press the button that flies it. **Skip ahead** on the Flight Deck passes over the long coasts.

To brake in the air, choose **Aerobraking**, pick a world, an arrival speed and a height inside the green corridor, and press the button that flies it. The ship starts a minute above the air.

To leave the ship, land or choose a named place, then press **Walk outside** or **Take the rover**. Drag to look round.

To shape a burn, choose **Burn Handles**, or **Map** among the Flight Deck cameras, and pull an arrow. Hold `⌥` for fine steps.

To dock, open the **Docking** page on the Flight Deck, pick a station, press **Start beside the port**, then **Dock on autopilot**. By hand, come in under 0.40 m/s, within 35 cm of the axis and 4° of straight.

The **Science** page on the Flight Deck turns each overlay on or off. Turn on **Forces** there for the **J2 bulge** and **Sunlight** switches. Two sliders set how much area sunlight meets for each kilogram, and how well the surface reflects. Ship and probes have their own values, and Heliora remembers them.

For the sky, use the four switches under **Sky** on the same page: **Figures**, **Names**, **RA / Dec** and **Ecliptic**. They also work in presets and in the Solar Orrery. To see a galaxy or nebula, open **Catalog**, choose **Deep sky** and click one. The telescope turns to it, and the ship keeps its target.

To see an eclipse, open Solar Atlas, choose **Events** and press **Watch**.

### Rules

New flights use Free Flight: real gravity, real light and nothing to fight. Settings also offers two rule sets from an earlier milestone. Both show contacts, weapons and warnings, and further work on them is on hold.

| Rules | What changes |
| --- | --- |
| Free Flight | The simulator alone: no heat limits, damage or contacts |
| Full Systems | Heat, damage and sensors matter |
| Hardcore Sim | Full Systems, and you see distant contacts where they were when their light left |

These keys only work with systems on:

| Action | Keyboard | Controller |
| --- | --- | --- |
| Radiators out, half or folded | `R` | Hold the left stick in, D-pad up |
| Radar | `G` | Hold the left stick in, D-pad left |
| Next contact | `V` | Hold the left stick in, D-pad right |
| Face the contact | `B` | Right stick click |
| Fire at a target drone | `F` | Hold the left stick in, D-pad down |
| Take AURELIA-9's advice | `H` | View |

Saves from 1.0.0 open as Free Flight and fly as they did.

## Build

Requires Xcode 27 with the Metal toolchain.

```sh
swift build -c release -j 4
swift test -j 4
scripts/build_dmg.sh
```

`python3 scripts/make_sky.py` rebuilds the star file from Wikidata. The finished file is in the repository, so a build does not need it.

The script writes `dist/Heliora-1.12.0.dmg` with its checksums.

| Command | Result |
| --- | --- |
| `HelioraApp --capture-screenshots <folder>` | The numbered, `m1-`, `sim1-`, `sim2-`, `v130-`, `v140-`, `v150-`, `v160-`, `v170-`, `v180-` and `v190-` screenshots, 2560×1600. Add `--only v190-` for one set, or `--window 1180x780` for another size |
| `HelioraApp --capture-screenshots <folder> --showcase-stop 6` | One stop of the tour. `--leg`, `--share` and `--light` choose the moment and the look |
| `HelioraApp --render-scenes <folder> --showcase-times 30,120` | The tour's view at those seconds, without panels |
| `HelioraApp --render-scenes <folder> --only cinema` | The ship, exhaust, entry and planet views of 1.7.0, without panels |
| `HelioraApp --render-scenes <folder> --only v180-` | The four showcase scenes of 1.8.0 from every seat, without panels |
| `HelioraApp --render-scenes <folder> --only v190-` | The entries, lights, plumes, tails and landings of 1.9.0, without panels |
| `HelioraApp --benchmark-metal` | Frame times off screen at 2560×1600. Add `--only Showcase` for part of it |
| `HelioraApp --verify-recording <file>` | Replays a recorded flight and checks that it ends in the same state |
| `HelioraApp --self-check` | Opens every page live for a few seconds and reports what it drew |

These commands use the CPU solver, play no sound and leave your saved flight alone.

## How it works

| Module | Role |
| --- | --- |
| `HelioraCore` | Ephemeris, orbits, flight, planner, autopilot, commands, heat, damage and sensors |
| `HelioraMLX` | Particles, trip searches and large sets of orbits on the GPU through MLX. Only number arrays, no language models |
| `HelioraMetal` | Shaders, meshes, camera and renderer |
| `HelioraAudio` | Sound synthesis and spatial playback |
| `HelioraInput` | Keyboard and game controllers |
| `HelioraUI` | Pages, theme and settings |
| `HelioraApp` | Entry point, menus and command-line tools |

### What is real

Planets follow the Jet Propulsion Laboratory's approximate elements, which are valid from 3000 BC to 3000 AD. Sizes, masses, distances and gravity are real. Transfers are solved with the same equations used for real missions.

Some things are simplified or invented:

- Stars stand at their J2000 places, and those places do not change with the date. Their own motion up to 2549 is left out: most bright stars would move by less than a tenth of a degree, and Alpha Centauri by about half a degree.
- The solar wind is made up, with the habits of the real one. Plume grains fly 60 times faster than in life.
- Surface temperatures come from simple rules for each world, not from weather records. The upper air of Venus is thicker than the real one, so it holds slow arrivals at almost any height.
- The star list comes from Wikidata. It holds about 98% of the stars to magnitude 7. About forty between magnitudes 4.7 and 6 are missing, most of them doubles, and some variable stars shine at their brightest.
- The band, bulge, rift and dark clouds of the Milky Way sit at their galactic places. The finer structure is made up.
- Deep-sky objects have their real place, size, tilt, brightness and distance. The pictures are drawn by shaders to look like each object and are not photographs. In the telescope they are brighter and more colourful than an eye would see.
- Constellation lines are traditional figures drawn for Heliora. Astronomers have agreed on the borders and names, but not on the lines.
- A bright world in view hides faint stars, as it does for a real eye or camera.
- Moons follow average orbits. Where they stand on a given day in 2549 is illustrative.
- The ship feels its main body, with the J2 bulge when it has one, and the pull of every other body as a point of mass.
- Ceres, Vesta and the comets follow fixed orbits from today's elements. Real comets are nudged by planets and by their own jets, so their places and the event dates in 2549 are illustrative.
- Heights of Earth, Mars and the Moon are measured, with a point every few kilometres. Finer ground, and all ground on other worlds, is made up to fit each world. Details are in [docs/LANDMARKS.md](docs/LANDMARKS.md).
- Drag and entry heating follow standard engineering formulas. In Free Flight the ship is never damaged.
- The gap between the ship and its entry shock follows a standard formula for blunt bodies. The glow, its colours and the length of its trail are drawn to look right, not solved.
- Light that a planet throws on the ship uses one mean colour for each world. It does not know which clouds or seas are below.
- The torch shows shock diamonds in open space, where a real plume would spread and lose them. They are there for looks.
- The small craters and ridges you see close to a world from orbit are made up. So are many craters under about 150 km on the Moon and Mars, which are added to the measured heights.
- The ring ice stands farther apart than the real thing, so that a ship can fly in it. Jupiter's rings are shown brighter than an eye would see.
- The giants have no ground. The ship floats near their cloud tops.
- Planned trips are solved around the Sun alone and then flown in the full gravity field. The flight computer makes small corrections on the way.
- The three stations are fiction. They keep perfect circular orbits, so the bulge does not act on a ship within 50 km of one.
- The bulge is the J2 term alone. Finer lumps in a planet's gravity are left out.
- Sunlight pushes straight away from the Sun, as on a ball. It stops in full shadow and fades in half shadow. It is off until you switch it on.
- **Skip ahead** and **Start beside the port** save waiting. Everything else is flown.
- Lagrange points use the circular restricted three-body model.
- Light in an eclipse follows the real angular sizes of the Sun and the body in front. The copper glow on the Moon is brighter than an eye would see.
- Auroras on the giant planets shine mostly in ultraviolet and infrared. Here they are shown in soft visible colours.
- Comet nuclei are drawn as spheres. The orrery shows comet tails larger than scale.
- Phobos, Deimos and other very small moons pull a little farther than they should, so that you can hold station beside them.
- The ship, its engine and the Dyson beacons are fiction. The rocket equation that governs them is not.
- The contacts, the damage model and the weapons are fiction built on real heat, optics and orbital motion.
- The orrery compresses distance so that every planet fits on one screen. Directions are true.

### Compute

MLX positions the asteroid belt and the beacons on the GPU. Heliora checks it against the CPU at launch and falls back if they disagree. There is no AI model in the app. AURELIA-9 follows written rules. Set `HELIORA_COMPUTE=cpu` to force the CPU, and `HELIORA_GPU_PARITY=1` to include the GPU comparison in the tests.

## Next

[The roadmap](docs/ROADMAP-2.0.0.md) puts the simulator first. Its three phases, the astrodynamics tools, the small forces, the real sky and the new light and materials are built. Combat, the Dyson foundry and two-player flight are parked as a long-term option.

## License

[MIT](LICENSE). Third-party code, map and star data credits are in [NOTICE](NOTICE). The full license texts are in [LICENSES](LICENSES) and inside the app.
