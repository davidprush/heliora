# Heliora

A native Solar System flight simulator for Apple Silicon Macs, set in the year 2549 and written in Swift, SwiftUI and Metal.

![Comet C/2549 Heliora with its cyan ion tail and golden dust tail](docs/screenshots/v111/v111-01-comet-dual-tail-dark.png)

- **Explore deep-space phenomena.** Fly alongside active **Comet C/2549 Heliora** (cyan-blue anti-solar ion tail + curved golden dust tail), backlit **Enceladus** south-polar cryovolcanic plumes, **Io** volcanic jets, and instanced tumbling asteroid-belt survey waypoints.
- **Scan worlds live on MLX GPU.** Run the 64-band `0.40–4.20 µm` **MLX Spectral & Anomaly Scanner** (`H₂O`, `CH₄`, `SiO₂`, `Fe–Ni`, `CHON`), **MLX Aerobraking Corridor** solver, and **Metal + MLX Telemetry** drawer directly on the Flight HUD.
- **Rove across three worlds.** Deploy the articulated 6-wheel rover on **Luna** (*Mare Tranquillitatis*), **Mars** (*Jezero Ridge*), or **Titan** (*Kraken Mare Shore*) with core-sample drilling, elevation profiles, science beacons, and orbital relay telemetry.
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


## Heliora 1.11.0

Deep Space Mastery and the Apple Silicon showcase, built on the 1.10.0 living Solar System: an active dual-tail comet, backlit Enceladus plumes, a docking alignment camera with the 3D Navball, the MLX spectral scanner and aerobraking corridor, and articulated rovers on Luna, Mars and Titan.

| Comet C/2549 dual tails | Enceladus plumes |
| --- | --- |
| ![Comet C/2549 Heliora with its cyan ion tail and golden dust tail](docs/screenshots/v111/v111-01-comet-dual-tail-dark.png) | ![Backlit south-polar ice plumes of Enceladus](docs/screenshots/v111/v111-02-enceladus-plumes-dark.png) |
| **Docking alignment camera** | **Titan surface rover** |
| ![Docking alignment camera lined up with Meridian Orbital Dock](docs/screenshots/v111/v111-03-docking-cam-dark.png) | ![The articulated rover on Titan beside the landed ship](docs/screenshots/v111/v111-04-titan-rover-dark.png) |
| **MLX spectral scanner and aerobrake corridor** | **Showcase Director** |
| ![The MLX spectral scanner and aerobraking corridor over Mars](docs/screenshots/v111/v111-05-mlx-spectral-aerobrake-dark.png) | ![Saturn eclipse with the expanded Showcase Director](docs/screenshots/v111/v111-06-showcase-director-dark.png) |

From 1.10.0:

## Heliora 1.10.0

Living Solar System and deep-space photorealism, built on the 1.9.0 foundations of atmospheric entry, dynamic worlds and the blurred-glass cockpit.

| Station docking | Saturn ring eclipse |
| --- | --- |
| ![ISV Meridian lined up with Meridian Orbital Dock](docs/screenshots/v110/v110-01-station-docking-dark.png) | ![Saturn's rings crossing the planet in eclipse](docs/screenshots/v110/v110-02-saturn-eclipse-dark.png) |
| **Solar coronal mass ejection** | **Multi-hop planner, light mode** |
| ![A coronal mass ejection arching off the Sun](docs/screenshots/v110/v110-03-solar-cme-dark.png) | ![The MLX multi-hop itinerary from Earth to Saturn](docs/screenshots/v110/v110-04-multihop-planner-light.png) |
| **Mars surface rover** | **Showcase Director** |
| ![The articulated rover and a science beacon beside the landed ship](docs/screenshots/v110/v110-05-mars-rover-dark.png) | ![Earth re-entry plasma and polar auroras in Showcase Director](docs/screenshots/v110/v110-06-showcase-director-dark.png) |

From 1.9.0:

| Entry at Titan | On the flight deck during an entry |
| --- | --- |
| ![Violet plasma over the haze of Titan](docs/screenshots/v190/v190-04-titan-entry-dark.png) | ![Thermal page in the middle](docs/screenshots/v190/v190-02-earth-entry-cockpit-dark.png) |
| **Aerobraking at Mars** | **Plumes on Io** |
| ![The corridor and the orbit after the pass](docs/screenshots/v190/v190-20-planner-aerobrake-orbit-dark.png) | ![Grains over the vents of Io](docs/screenshots/v190/v190-09-io-plumes-dark.png) |
| **On foot on the Moon** | **Aurora, light mode** |
| ![The ship from outside](docs/screenshots/v190/v190-17-on-foot-moon-dark.png) | ![Lights over the Earth's night side](docs/screenshots/v190/v190-06-earth-aurora-light.png) |

From 1.8.0:

| Down through the clouds | On the flight deck among the ice |
| --- | --- |
| ![The ship in front of cumulus](docs/screenshots/v180/v180-24-earth-cloud-dive.png) | ![Canopy and live screens over Saturn's rings](docs/screenshots/v180/v180-21-saturn-ring-skim-flight-deck.png) |
| **Low through a canyon on Mars** | **Live sweep of a launch window** |
| ![The ship and its shadow in Coprates Chasma](docs/screenshots/v180/v180-30-mars-canyon-wall.png) | ![The live sweep with the Metal and MLX panel](docs/screenshots/v180/v180-04-live-mlx-sweep-dark.png) |
| **Clouds from the pilot's seat, light mode** | **Live Sweep in the planner** |
| ![Cloud dive with readings](docs/screenshots/v180/v180-05-flight-deck-clouds-light.png) | ![The planner's Live Sweep page](docs/screenshots/v180/v180-07-planner-live-sweep-dark.png) |

From 1.7.0:

| Warm light from Mars | Shock diamonds in the torch |
| --- | --- |
| ![The ship over the daylit limb of Mars](docs/screenshots/v170/v170-22-ship-mars-fill.png) | ![The torch from the side](docs/screenshots/v170/v170-26-ship-plume.png) |
| **Entry over the Earth** | **Saturn, lit from behind** |
| ![Shock and ion glow around the ship](docs/screenshots/v170/v170-28-entry-earth.png) | ![Saturn's rings and shadow](docs/screenshots/v170/v170-38-world-saturn-backlit.png) |
| **Low over the Moon** | **Thrusters on every side** |
| ![Craters near the terminator](docs/screenshots/v170/v170-42-world-moon-relief.png) | ![Thruster puffs on the Flight Deck](docs/screenshots/v170/v170-05-flight-deck-ship-rcs-dark.png) |

From 1.6.0:

| Orion with its constellations | Andromeda by telescope |
| --- | --- |
| ![Orion with constellation figures](docs/screenshots/v160/v160-02-orion-constellations-dark.png) | ![The Andromeda Galaxy](docs/screenshots/v160/v160-04-andromeda-m31-dark.png) |
| **The Orion Nebula** | **The ecliptic from Earth orbit** |
| ![The Orion Nebula](docs/screenshots/v160/v160-05-orion-nebula-m42-dark.png) | ![Ecliptic and constellations over the Earth](docs/screenshots/v160/v160-10-ecliptic-summer-dark.png) |
| **A galaxy on the Flight Deck telescope** | **Equatorial grid, light mode** |
| ![The telescope on Andromeda](docs/screenshots/v160/v160-13-flight-deck-telescope-m31-dark.png) | ![Equatorial grid over Orion](docs/screenshots/v160/v160-12-equatorial-grid-light.png) |

From 1.5.0:

| Molniya orbit | Solar sail and its twin |
| --- | --- |
| ![Molniya orbit with its ground track](docs/screenshots/v150/v150-03-molniya-ground-track-dark.png) | ![A solar sail pushed off its path](docs/screenshots/v150/v150-04-solar-sail-drift-dark.png) |
| **The push stops in shadow** | **How fast an orbit turns** |
| ![The sail in the Earth's shadow, light mode](docs/screenshots/v150/v150-05-solar-sail-shadow-light.png) | ![Drift rates beside the ground track, light mode](docs/screenshots/v150/v150-08-orbit-drift-rates-light.png) |
| **Bulge and sunlight at Jupiter** | **A probe carried by sunlight** |
| ![Force arrows at Jupiter](docs/screenshots/v150/v150-06-force-overlay-dark.png) | ![A probe and its twin](docs/screenshots/v150/v150-07-probe-drift-dark.png) |

From 1.4.0:

| Porkchop plot | Gravity assist |
| --- | --- |
| ![Porkchop plot from Earth to Mars](docs/screenshots/v140/v140-02-porkchop-dark.png) | ![Earth to Mercury by way of Venus](docs/screenshots/v140/v140-03-gravity-assist-dark.png) |
| **Burn handles on the map** | **Orbital elements and ground track** |
| ![Burn handles around Earth](docs/screenshots/v140/v140-01-burn-handles-dark.png) | ![Ground track in light mode](docs/screenshots/v140/v140-05-orbit-ground-track-light.png) |
| **Docked at Selene Gateway** | **Ares Spire over Mars** |
| ![Docked in lunar orbit](docs/screenshots/v140/v140-07-docked-selene-dark.png) | ![Ares Spire over Mars](docs/screenshots/v140/v140-08-ares-spire-dark.png) |

From Sim Phase 3:

| Saturn's ring shadow | Earth–Moon eclipse |
| --- | --- |
| ![Saturn ring shadow preset](docs/screenshots/v130/v130-23-preset-saturn-ring-shadow.png) | ![The Moon's shadow on Earth](docs/screenshots/v130/v130-20-preset-eclipse.png) |
| **Jupiter's moons in step** | **Mars transfer window** |
| ![Galilean resonance preset](docs/screenshots/v130/v130-26-preset-galilean-io-shadow.png) | ![Mars transfer window preset](docs/screenshots/v130/v130-29-preset-mars-window.png) |
| **Science overlays at Saturn** | **Lagrange points in light mode** |
| ![All overlays during the tour](docs/screenshots/v130/v130-15-showcase-science.png) | ![Lagrange points preset](docs/screenshots/v130/v130-32-preset-lagrange-light.png) |
| **Halley, end of the tour** | **Kraken Mare on Titan** |
| ![Halley's two tails](docs/screenshots/v130/v130-14-showcase-halley.png) | ![Over Kraken Mare](docs/screenshots/v130/v130-34-preset-kraken-light.png) |

From Sim Phase 2:

| Entry over Earth | Among Saturn's ring ice |
| --- | --- |
| ![Entry glow over Earth](docs/screenshots/sim2/sim2-23-entry-earth.png) | ![Ice in Saturn's B ring](docs/screenshots/sim2/sim2-25-rings.png) |
| **Above the clouds** | **Jupiter's rings, lit from behind** |
| ![Flying over clouds](docs/screenshots/sim2/sim2-27-earth-clouds.png) | ![Jupiter's faint rings](docs/screenshots/sim2/sim2-22-jupiter-rings-backlit.png) |
| **Landed at Tranquility Base** | **Over the Himalayas** |
| ![Landed on the Moon](docs/screenshots/sim2/sim2-01-surface-hud-moon.png) | ![Mount Everest in the distance](docs/screenshots/sim2/sim2-04-surface-hud-himalaya-light.png) |

From Sim Phase 1:

| Lunar eclipse | Aurora over the Arctic |
| --- | --- |
| ![The Moon in the Earth's shadow](docs/screenshots/sim1-02-flight-deck-lunar-eclipse.png) | ![Aurora curtains over the Arctic](docs/screenshots/sim1-28-sky-aurora-limb.png) |
| **Io's shadow on Jupiter** | **Halley after perihelion** |
| ![Io's shadow on Jupiter](docs/screenshots/sim1-04-flight-deck-io-shadow.png) | ![Halley with its ion and dust tails](docs/screenshots/sim1-26-sky-comet.png) |
| **Enceladus and its jets** | **Solar Orrery** |
| ![Ice jets on Enceladus](docs/screenshots/sim1-05-flight-deck-enceladus-plumes.png) | ![Solar Orrery](docs/screenshots/sim1-13-solar-orrery.png) |
| **Catalog** | **Events** |
| ![Catalog with live distances](docs/screenshots/sim1-08-solar-atlas-catalog.png) | ![Predicted events in light mode](docs/screenshots/sim1-11-solar-atlas-events-light.png) |

Every picture is in [docs/screenshots](docs/screenshots). Those in [v111](docs/screenshots/v111) show this version.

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

The script writes `dist/Heliora-1.11.0.dmg` with its checksums.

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
