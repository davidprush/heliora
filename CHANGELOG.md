# Changelog

## 1.8.0 Metal & MLX Volumetric Showcase (build 10)

Clouds, ring ice and launch windows are now worked out live on the graphics chip. Flight has not changed: recordings from 1.3.0 to 1.7.0 replay to the same state.

### Added

- Clouds with depth on the Earth, Jupiter and Saturn that you can fly through. They shade themselves, shine at their edges near the Sun, and stay steady from frame to frame.
- 12,288 lumps of ice around the ship in Saturn's rings, each with its own shape, spin and drift. Entry sparks, comet dust and the asteroid belt use the same engine.
- MLX as the engine for these particles, with a Swift fallback. Settings, Graphics, Compute switches between them.
- Live Sweep in the Maneuver Planner: thousands of departure and arrival dates tried together, also by way of another planet, while you move the sliders. A click picks a trip, and the ship can fly it.
- A 3D flight deck for the cockpit camera, with canopy frame, reflecting glass, planet light, and live screens for attitude, orbit, and drive with heat.
- A panel of Metal and MLX readings: frame rate, time of each pass, particles, sweeps and memory. Press the backslash key.
- Four showcase presets: Saturn ring skim, Earth cloud dive, Mars canyon low pass and Live MLX transfer sweep, each with three seats.
- Craters a few metres across and boulders farther out on rocky worlds.

### Changed

- Ground shadows use four maps instead of three and blend where they meet, so near shadows are sharper and far ridges still cast theirs.
- The benchmark lists the time of each Metal pass.

### Fixed

- Names in the 3D views keep clear of panels, buttons, the playback bar and the edge of the window.
- The three screens of the 3D flight deck fit between the side panels and above the controls at every window size, with larger letters.

## 1.7.0 Photorealistic Ship, Planets & Visual Effects (build 9)

The ship, the worlds and the gas around them are lit and shaded anew. Flight has not changed: recordings from 1.3.0 to 1.6.0 replay to the same state.

### Added

- Light from worlds on the hull: blue-white earthshine, ochre from Mars, amber from Jupiter and Saturn, grey from the Moon. It follows distance and phase, and shiny plates mirror the world below.
- Physically based hull materials: painted plates, brushed titanium with a stretched highlight, charcoal heat tiles in staggered rows, carbon panels, wear, soot and seams.
- Shadows of the ship on itself that are sharp near what casts them and soften with distance.
- Shock diamonds in the torch plume. They stretch with throttle, and the plume narrows in air.
- Thruster puffs from the ports that really give the push or turn you ask for, sixteen in all. A broken cluster stays shut.
- Entry gas that follows speed and air density: a shock that closes up as the ship gets faster, a violet skin of ions, a glowing nose and a trail behind the ship.
- Air that shimmers behind the torch and around an entry.
- A solar glare that sits on the Sun and hides behind worlds.
- Small craters and ridges on rocky worlds and icy moons when the camera comes close.
- 31 new scenes in the picture and benchmark tools.

### Changed

- Atmospheres have separate layers of clear air and dust, ozone over the Earth, and red light along the terminator.
- The Earth's clouds float above the ground and throw their shadows where the Sun puts them. Sun glint on the sea has a bright core and a wide sheen, and city lights stay on land.
- Bright light turns white the way film does, through a filmic curve in the ACES working space.
- The edge of Saturn's shadow on its rings is reddened by the planet's air.
- The Moon and Mars take their large craters from the measured maps alone, without made-up ones on top.
- Close views of worlds work only through the landforms in view, which makes them faster.
- Running an orbit preset 30 days ahead takes a little longer, so that the picture keeps 60 frames a second meanwhile.

## 1.6.0 Real Astronomical Sky & Observatory (build 8)

The sky behind the planets is now the real one. Every star, constellation and galaxy stands where astronomers find it, and the ship's telescope can look at the far ones.

### Added

- 15,341 real stars to magnitude 7, each with its own place, brightness and colour. They replace the invented star field.
- The Milky Way at its true place, with the bulge in Sagittarius, the Great Rift, and star clouds and dark clouds along the band.
- All 88 constellations, with traditional figures and names.
- An equatorial grid with right ascension and declination, and an ecliptic grid with longitude and latitude. Lines get finer as the telescope zooms in.
- Four Sky switches on the Science page, in presets and in the Explore menu: Figures, Names, RA / Dec and Ecliptic. Heliora remembers them.
- 43 deep-sky objects, among them Andromeda, the Orion Nebula, the Pleiades and both Magellanic Clouds. Choose one in the catalog and the telescope shows it with its position, constellation, size, brightness and distance.
- Three observatory presets: Orion & Milky Way, Andromeda by telescope, and Ecliptic & constellations. Leaving one returns your flight and your sky switches unchanged.
- A bright world or the Sun in view now hides faint stars, as it does for an eye.

### Changed

- The telescope shows its field in degrees or arcminutes when it looks at the deep sky.
- Saves, settings and recordings from earlier versions still open. Recordings from 1.3.0, 1.4.0 and 1.5.0 replay to the same state.

## 1.5.0 Precision Perturbations (build 7)

Planets are not perfect balls, and sunlight pushes. This version adds both, so orbits now turn and drift the way real ones do.

### Added

- The pull of flattened planets (J2) for the Earth, Mars, Jupiter, Saturn and every other body with a published figure, tilted with the body's real pole. It acts on the ship, on probes and on planned paths.
- Sunlight pressure, off until you switch it on. It follows distance from the Sun, stops in full shadow and fades in half shadow. Ship and probes each have an area-to-mass ratio and a reflectivity.
- Three presets: a Sun-synchronous orbit, a Molniya orbit with its ground track, and a solar sail that drifts away from a twin that feels no light.
- **+30 days** in those presets flies a month ahead and shows the drift that was flown beside the drift that theory gives.
- A fifth science overlay, Forces: arrows for the bulge and for sunlight, the shadowed part of the orbit, and live rates for the node and the periapsis.
- Drift rates on the Orbit & Ground Track page, and the push of sunlight on each probe.

### Changed

- The bulge is on in new and saved flights. Switch it off on the Science page to fly as before.
- Ground tracks and planned burns include the small forces.
- Saves and recordings from earlier versions still open. Recordings from 1.3.0 and 1.4.0 replay to the same state.

## 1.4.0 Astrodynamics (build 6)

Plan a trip the way mission designers do, then fly the trip you planned. This version also gives you somewhere to dock and probes to send ahead.

### Added

- Burn handles in 3D: pull arrows on the map to change a burn, and see the new path, cost, burn length and countdown as you pull.
- A Map camera on the Flight Deck that shows the whole orbit from outside.
- Porkchop plots of launch energy or total Δv for any pair of planets. Click a point, and the ship can fly that transfer.
- Gravity assists: six planned routes, among them Earth–Venus–Mars and Earth–Jupiter–Saturn, with the pass height, the turn, the speed gained and what it saves against the direct trip. The ship flies them from departure to capture.
- Hohmann vs Torch: cost, travel time, highest speed and propellant share side by side, with a button to fly either.
- Orbit & Ground Track: the full set of orbital elements, and the path under the ship on a flat map and on the globe, for up to 12 turns.
- Three stations: Meridian Orbital Dock at Earth, Selene Gateway at the Moon and Ares Spire at Mars. Dock by hand or on autopilot, with range, closing speed, offset and attitude on the display.
- Flyby probes: release up to eight, each on its own path, with live telemetry and science data.
- **Skip ahead** passes over the waiting in a long trip. The physics stay the same.

### Changed

- The Maneuver Planner has six pages. The page from earlier versions is now called Transfer.
- Orbit lines fade away beside a station, so they do not cross it.
- Views over the ground, near comets and in fast tours take less work to draw. Every timed view keeps 95 of 100 frames under 16.7 ms on an M1 at 2560×1600.
- Saves and recordings from earlier versions still open, and a 1.3.0 recording replays to the same state.

## 1.3.0 Sim Phase 3 (build 5)

Heliora can now show you around. This version adds a guided tour, seven ready-made scenes and drawings that explain what you see.

### Added

- Showcase Mode: nine stops from Sol to Pluto and Halley in about eleven minutes, with smooth camera moves, captions and live figures. Pause, step back and forward, loop it, or leave at any point.
- Presets: Earth–Moon eclipse, Saturn ring shadow, Galilean resonance, Mars transfer window, Earth–Sun Lagrange points, Himalayan skim and Kraken Mare. Most have more than one view.
- Four science overlays: orbital elements, eclipse and ring shadows, Lagrange points, and distance and scale. Turn each on alone, or choose All or Minimal. Heliora remembers the choice.
- Shadow cones drawn at their real size, with umbra, penumbra and the share of sunlight that gets through.
- **Fly from here** moves the ship to what the tour or a preset is showing.
- An Explore menu with shortcuts, and a Science page on the Flight Deck.
- Commands to picture any moment of the tour and to time single scenes.

### Changed

- Planets and moons that fill the view take less work to draw.
- Tours and presets run beside your flight. Leaving one brings the flight back as it was.
- Astrodynamics tools move to a later version on the roadmap.
- Saves and recordings from earlier versions still open.

## 1.2.0 Sim Phase 2 (build 4)

You can now land. This version brings real ground, real skies and rings you can fly into.

### Added

- Ground on every solid world. Earth, Mars and the Moon use measured heights, and finer detail is made as you get closer.
- Landing gear, lift engines, hover, automatic landing, take-off and climb to orbit.
- A Surface tab with 74 landmarks, a surface camera, and instruments for height, sink rate, slope, air load and entry heat.
- Air drag and entry heating. Free Flight never damages the ship.
- Skies that follow the height of the ship and the Sun on every world with air, with volumetric clouds, haze and cloud shadows.
- A glowing shock wave around the ship on a fast entry.
- Saturn's D to F rings at their real distances, with tumbling ice up close, and Jupiter's faint rings lit from behind.
- Jupiter and Saturn have their real flattened shapes.
- Eyes that adapt to bright ground and dark skies, sea glint, and city lights seen from the air.
- Sound for wind, entry and touchdown. Wind and entry are silent where there is no air.

### Changed

- Astrodynamics tools move to Sim Phase 3 on the roadmap.
- Saves and recordings from earlier versions still open.

## 1.1.0 Sim Phase 1 (build 3)

The simulator comes first. This version deepens the Solar System and its light, and leaves combat out of Free Flight. The version number belongs to the simulation track. This build is newer than 2.0.0 Milestone 1 and contains all of it.

### Added

- Ceres, Vesta and three periodic comets: 1P/Halley, 2P/Encke and 67P/Churyumov–Gerasimenko.
- Comet tails. The blue ion tail points away from the Sun, the dust tail curves behind the comet, and both brighten towards perihelion.
- Lagrange points: Earth–Sun L1 to L5 and Earth–Moon L4 and L5, with markers, live distance and phase angle. The ship can be placed at each one.
- Eclipses worked out from the real geometry: umbra, penumbra and ring-shaped shadows of planets on moons, moons on planets, and either on the ship. The Moon turns copper red in the Earth's shadow.
- Ring shadows that soften with distance, and rings that glow when lit from behind.
- Ice plumes on Enceladus and Europa, and auroras on Earth, Jupiter, Saturn, Uranus and Neptune. One switch in Settings turns them off.
- Optical telescope on the Flight Deck: a live magnified view of the target with one-way light time, apparent width, resolution, field, aperture and phase angle. It says when another body blocks the view.
- Catalog on the Flight Deck and in the Solar Atlas, with live distance, light time, phase angle and apparent width for everything.
- Events: the next eclipses, shadow transits, transits, oppositions and perihelia. **Jump** sets the clock. **Watch** also moves the ship to a good seat.

### Changed

- New flights start in Free Flight, with no contacts, weapon readouts, warnings or combat keys. Full Systems and Hardcore Sim remain in Settings.
- A saved Milestone 1 flight in Full Systems opens once in Free Flight and is copied to `flight-2.0.0-m1.json` first. Saves from 1.0.0 still open and fly exactly as before.
- Dyson staging notes no longer appear in Free Flight.
- The names of bodies hidden behind another body are no longer drawn on top of it.
- The Solar Orrery draws faster, because its stars and orbits are kept between frames.

### Fixed

- Pixels at the edge of a planet could differ slightly between two pictures of the same scene.

## 2.0.0 Milestone 1 (build 2)

Foundations for the game: commands, heat, damage and sensors.

### Added

- One command pipeline. Keyboard, mouse, controller, autopilot, crew stations and AURELIA-9 all act on the ship through the same ordered commands.
- Flight recordings. A recording holds the starting state and every command, and replays to the identical result.
- Three flight rules: Free Flight, Full Systems and Hardcore Sim. Hardcore Sim adds light delay to every sensor track.
- Heat that matters. Radiators extend and fold, a heat sink buys time, the drive throttles back near the limit and shuts down at it.
- Damage by compartment: 19 parts, each with its own effect on thrust, turning, cooling, sensors or weapons. Repair with spare parts, or seal a leaking radiator.
- Ten contacts to find, from a derelict to freighters. Infrared listens silently. Radar and lidar see more and give the ship away.
- Tracks on the Flight Deck and the Solar Orrery, with range, closing speed, error and light delay.
- Target drones that can be tracked, hit and disabled.
- Rule-based advice from AURELIA-9, which explains itself and acts only when you accept.
- Synthesised sounds for radiators, contacts, hull stress, impacts and repairs.

### Changed

- New installs start in Full Systems. A 1.0.0 save opens as Free Flight, flies exactly as before, and is copied to `flight-1.0.0.json` first.
- The smallest window is 1180 by 780 points.

## 1.0.0 (build 1)

The first release: the Solar System simulator.

### Added

- Solar System in the year 2549: Sol, eight planets, Pluto, 21 moons and a 6,000-rock main belt.
- ISV Meridian with six-degree-of-freedom Newtonian flight, a fusion torch, finite propellant and radiators that heat up.
- Torch transfers that depart, flip, brake and arrive in orbit on their own.
- Maneuver Planner with launch-window search, Lambert transfers, burn breakdown and a hand-made burn with a live preview.
- Time warp from 1× to 100,000×, held back near planets and during burns.
- Metal renderer: Earth with coastlines, sea floor and city lights, atmospheres on every world that has one, rings, sunlight shadows, bloom and 4× MSAA.
- Solar Orrery, Solar Atlas and Ship Engineering pages.
- Synthesised spatial sound with a cinematic and a realistic vacuum mode.
- Keyboard, mouse, Xbox, PlayStation and MFi controllers.
- System, light and dark appearance.
- Orbit math on the GPU through MLX, with a deterministic Swift CPU solver.
- Staged interfaces for 2.0.0: combat, Dyson foundry, tactical advice, missions and co-op.
