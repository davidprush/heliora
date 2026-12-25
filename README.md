# Heliora

A native Solar System flight simulator for Apple Silicon Macs, set in the year 2549 and written in Swift, SwiftUI and Metal.

![Flight Deck with the telescope on Saturn](docs/screenshots/sim1-01-flight-deck-telescope.png)

- **Fly ISV Meridian.** Six degrees of freedom, real gravity, a fusion torch with a 1,497 km/s budget, and radiators that glow as they load up.
- **Go anywhere.** Sol, eight planets, Pluto, Ceres, Vesta, 21 moons and three periodic comets, at true size and true distance. Seven Lagrange points are marked. The torch reaches Mars in about two weeks of simulated time.
- **Watch an eclipse.** Shadows fall where the geometry puts them: a copper-red Moon, the Moon's shadow on Earth, Io's dot on Jupiter.
- **Look closer.** A one-metre telescope shows the target live, with its light time, apparent width and phase angle.
- **Find the next event.** Eclipses, transits, oppositions and perihelia are predicted. Jump to one, or let Heliora fly you to a good seat.
- **Chase a comet.** Halley, Encke and 67P grow a blue ion tail and a curved dust tail as they near the Sun.
- **See the quiet things.** Ice jets on Enceladus and Europa, and auroras on five planets.
- **Plan like a navigator.** Launch-window search, Lambert transfers, burn breakdown and a hand-made burn with a live orbit preview.
- **Skip the waiting.** Time warp runs from 1× to 100,000× and slows by itself near planets and burns.
- **An Earth worth visiting.** NASA imagery, crisp coastlines, city lights at night and a thin blue atmosphere on the limb.
- **Sound made live.** Hear the torch through the hull, or switch to realistic vacuum.
- **Keyboard, mouse or controller.** Xbox, PlayStation and MFi controllers connect while you fly.
- **Private.** No accounts, no network access and no analytics.

| Lunar eclipse | Aurora over the Arctic |
| --- | --- |
| ![The Moon in the Earth's shadow](docs/screenshots/sim1-02-flight-deck-lunar-eclipse.png) | ![Aurora curtains over the Arctic](docs/screenshots/sim1-28-sky-aurora-limb.png) |
| **Io's shadow on Jupiter** | **Halley after perihelion** |
| ![Io's shadow on Jupiter](docs/screenshots/sim1-04-flight-deck-io-shadow.png) | ![Halley with its ion and dust tails](docs/screenshots/sim1-26-sky-comet.png) |
| **Enceladus and its jets** | **Solar Orrery** |
| ![Ice jets on Enceladus](docs/screenshots/sim1-05-flight-deck-enceladus-plumes.png) | ![Solar Orrery](docs/screenshots/sim1-13-solar-orrery.png) |
| **Catalog** | **Events** |
| ![Catalog with live distances](docs/screenshots/sim1-08-solar-atlas-catalog.png) | ![Predicted events in light mode](docs/screenshots/sim1-11-solar-atlas-events-light.png) |

Every picture is in [docs/screenshots](docs/screenshots). Those that start with `sim1-` show this version.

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
| Pause | `P` | Menu |

New to it? Press `Tab` until the target is the one you want, then `T`. The autopilot does the rest.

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

The script writes `dist/Heliora-sim-phase-1.dmg` with its checksums.

| Command | Result |
| --- | --- |
| `HelioraApp --capture-screenshots <folder>` | The numbered, `m1-` and `sim1-` screenshots, 2560×1600. Add `--only sim1-` for one set |
| `HelioraApp --benchmark-metal` | Frame times off screen at 2560×1600 |
| `HelioraApp --verify-recording <file>` | Replays a recorded flight and checks that it ends in the same state |
| `HelioraApp --self-check` | Opens every page live for a few seconds and reports what it drew |

These commands use the CPU solver, play no sound and leave your saved flight alone.

## How it works

| Module | Role |
| --- | --- |
| `HelioraCore` | Ephemeris, orbits, flight, planner, autopilot, commands, heat, damage and sensors |
| `HelioraMLX` | Orbit math on the GPU through MLX |
| `HelioraMetal` | Shaders, meshes, camera and renderer |
| `HelioraAudio` | Sound synthesis and spatial playback |
| `HelioraInput` | Keyboard and game controllers |
| `HelioraUI` | Pages, theme and settings |
| `HelioraApp` | Entry point, menus and command-line tools |

### What is real

Planets follow the Jet Propulsion Laboratory's approximate elements, which are valid from 3000 BC to 3000 AD. Sizes, masses, distances and gravity are real. Transfers are solved with the same equations used for real missions.

Some things are simplified or invented:

- Moons follow average orbits. Where they stand on a given day in 2549 is illustrative.
- The ship feels its main body and the pull of every other body as points of mass. Flattened planets, sunlight pressure and air drag are not modelled yet.
- Ceres, Vesta and the comets follow fixed orbits from today's elements. Real comets are nudged by planets and by their own jets, so their places and the event dates in 2549 are illustrative.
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

[The roadmap](docs/ROADMAP-2.0.0.md) puts the simulator first. Sim Phase 2 brings burn handles in 3D, porkchop plots, gravity assists, J2 gravity, docking and probes. Combat, the Dyson foundry and two-player flight are parked as a long-term option.

## License

[MIT](LICENSE). Third-party code and map credits are in [NOTICE](NOTICE). The full license texts are in [LICENSES](LICENSES) and inside the app.
