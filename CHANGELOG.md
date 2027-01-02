# Changelog

## 1.16.0 Co-Op Lobby Overlay (build 31) — 2027-01-02

### Changed

- The **Cross-Network Co-Op Lobby** opens as a centered overlay on the Flight Deck from all three entry points: **Flight → Cross-Network Co-Op Lobby**, ⌥⌘L, and the Flight Deck button. It is no longer part of the center column, and opening it does not move the other panels.
- Press Esc or use the lobby's close button to close the overlay and return to the Flight Deck. Closing the overlay keeps the current co-op session.
- On narrow windows, the camera toolbar wraps onto two rows so the left and right Flight Deck panels remain fully visible. Wider windows keep the single row.
- Build number is 31.

### Fixed

- The lobby's **LAN Bonjour** connection label can wrap onto two lines and is no longer truncated.

## 1.16.0 Flight Deck Entry Points (build 30) — 2027-01-02

### Added

- **Exploration Expeditions** can be opened from **Explore → Exploration Expeditions**, the shortcut ⌥⌘E, or the **Exploration Expeditions** button on the Flight Deck.
- **Photo Mode** can be opened from **View → Photo Mode**, the shortcut ⌥⌘P, or the **Photo Mode** button on the Flight Deck.
- **Cross-Network Co-Op Lobby** can be opened from **Flight → Cross-Network Co-Op Lobby**, the shortcut ⌥⌘L, or the **Cross-Network Co-Op Lobby** button on the Flight Deck.
- The three Flight Deck buttons use the existing glass pill style and sit under the camera row.

### Changed

- Build number is 30. The 1.16.0 interface design is otherwise unchanged.

## 1.16.0 Adaptive Quality, Guided Expeditions & Photo Mode (build 29) — 2027-01-02

Heliora 1.16.0 adds hardware-based graphics tiers, adaptive quality, guided exploration expeditions, and Photo Mode, with smoother rendering on Apple Silicon. Earlier flight recordings continue to replay bit-identically.

### Added

- **Graphics Tiers:** Automatic hardware selection and Essential, Balanced, High, Classic, and Custom settings; adaptive render scaling; 60 fps default pacing and support for 120 Hz displays; migration of 1.15.0 graphics settings.
- **Exploration Expeditions:** *Earth to the Moon*, *Mars Descent*, and *Saturn's Backlit Rings*, with objectives, Flight Log entries, and restoration of the previous flight.
- **Photo Mode:** Adjustable field of view, Hide HUD, Full Frame and 2.39:1 framing, high-quality 28-step atmospheric export on High, postcards, and clean local PNG export.
- **Encrypted Expedition Synchronization:** `ExpeditionSyncCue` shares expedition start, completion, and exit with paired co-op Macs.

### Changed

- **Render Pipeline Preparation:** Every frame-path render and compute pipeline goes through `PipelineRegistry` and is prewarmed, using a persistent `MTLBinaryArchive`.
- **Performance:** Adaptive quality, per-tier terrain streaming budgets, and per-tier live-sweep cadence now apply during flight. Nearby transfer corridors are cached, and deck benchmarks honor the selected tier profile and sample settings.
- **Metal 4:** Metal 4 command submission is deferred; Heliora continues to use Metal 3.2. See [docs/METAL4-EVALUATION.md](docs/METAL4-EVALUATION.md).

### Fixed

- Removed cold-start and first-use rendering spikes on Apple M1 and M5, and improved live-sweep performance for M1 seat sweeps.
- Live Sweep now advances its generation when a new sweep starts and discards stale results.
- `--self-check --json` reports the version and build number from the app bundle.

### Verification

- Both test configurations executed 450 tests with 0 failures.
- Released DMG: `Heliora-1.16.0-build29.dmg`, SHA-256 `004484ba481179a8210cc08d8ab637917fc99c09e03a275b7550c661aa9a9266`.
- Tests carried over to the next version are listed in [docs/NEXT_VERSION_TESTS.md](docs/NEXT_VERSION_TESTS.md).

## 1.16.0 build 28

- Deck and live scenes now start new particle kinds without blocking the frame, matching the benchmark builder. This removes the fast-tour and Mars-transfer-window scene-build spikes that returned after the non-blocking init was limited to the benchmark builder.
- Showcase sweep reuse stays on the tested two-second step; the tier cadence field is not applied there.
- Essential tier internal render scale lowered from 0.85 to 0.72 for the base M1, from the build 25 M1 report.

## 1.16.0 (build 26) — 2027-01-02

- **M5 Optimization & Hitch Removal:** Added `FrameProfiler` (`os_signpost` + per-frame/cold-start tracing), `PipelineRegistry` with persistent `MTLBinaryArchive` (keyed by OS/GPU/shader SHA-256), prewarming of scene/surface/terrain/air/grain pipelines, per-tier `StreamingBudget` + memory-pressure cache trimming, and non-blocking `ParticleDesk` initialization. Eliminated isolated spikes across all 4 spike scenes.
- **Automatic Quality Tiers & 120 Hz Pacing:** Added `HardwareProfile` (M1/<16 GB → Essential, M1 Pro+/M2–M4 → Balanced, M5+ → High, unknown → Essential), `RenderQualityProfile` (Classic, Essential, Balanced, High, High 120), `AdaptiveQualityController`, `DisplayPacing` (60 fps default, Automatic 120 Hz on M5+ 120 Hz displays), and 1.15.0 `GraphicsSettings` migration. High tier renders at full 1.0 internal scale in every scene with 16-step atmospheres.
- **Metal 4 Evaluation:** Evaluated `MTLGPUFamily.metal4` / `apple10` on Apple M5; deferred Metal 4 command submission (recorded in `docs/METAL4-EVALUATION.md`) because CPU encoding is 0.14–0.28 ms (< 6% of frame time).
- **Enhancements:** Added three guided Exploration Expeditions (Earth to the Moon, Mars Descent, Saturn's Backlit Rings) with Flight Log entries and flight restoration; clearer/smoother Live Sweep status and solver/generation validation; and Photo Mode (FOV, Hide HUD, Full Frame / 2.39:1, High-tier 28-step export, clean local PNG with private metadata stripped, local-only freeze in co-op).
- **Fixes:** Widened right-edge Flight Deck orbit readout column (248 → 274 pt), extended `detailScale` test coverage, and changed `scripts/build_dmg.sh` default to `JOBS=2`.


## 1.15.0 Cross-Network Tailscale Co-Op, Shared Exploration & Performance (build 23)

Wires the Co-Op Lobby and Pair a Mac views end-to-end to `CrossNetworkCoopTransport`, replaces the fallback probe with real Network.framework TCP socket probing and timeouts, records real simulation details on saved Flight Postcards, aligns `BenchmarkCatalog` entry scene names with `--benchmark-metal` output, and optimizes the 3-body transfer sweep and sweep queue QoS on Apple Silicon M1. Earlier flight recordings continue to replay bit-identically.

### Changed

- **Live UI Transport Wiring:** Wired `AppModel` (`AppModelCrossNetwork.swift`) and `CrossNetworkCoopUI` directly to `CrossNetworkCoopTransport` for Find -> Compare (4 astronomy symbols + 6 digits) -> Allow pairing, ordered TCP fallback connection, Shared Demo Director cue broadcast/receive, and immediate disconnect on Revoke.
- **Real TCP Fallback Probing:** Added `OrderedFallbackResolver.probeTCP` and `resolveTCP` using real `NWConnection` probes with enforced deadline timeouts.
- **Real Flight Postcards & Benchmark Catalog:** `saveFlightPostcard()` now saves actual reference body, surface/altitude state, computed 2549 Sol, and live crew callsigns; fixed the 3 atmospheric entry scene names in `BenchmarkCatalog`.
- **Transfer Sweep Performance & M1 Core Scheduling:** Transposed and precomputed per-leg terms with early-out pruning in `CPUTrajectorySweeper.sweep` (bit-identical output) and pinned `SweepDesk`'s worker queue to `.userInteractive` to eliminate M1 E-core bimodal frame spikes on Seat 3.

## 1.15.0 Cross-Network Tailscale Co-Op, Shared Exploration & Performance (build 22)

Brings encrypted cross-network Co-Op over Tailscale and LAN with a Scintora-aligned Find, Compare, Allow pairing flow, mutual Curve25519 authentication, ChaCha20-Poly1305 session encryption, strict ordered LAN-first fallback, Shared Demo Director, non-combat Co-Op Exploration Challenges, Guided Tour & Flight Log with Postcards, and a unified Solar System Sky Events calendar, alongside an extended Metal benchmark harness and targeted performance improvements. Earlier flight recordings continue to replay bit-identically.

### Added

- **Cross-Network Co-Op & Pairing (Tailscale + LAN):** Added `PeerIdentity` (Curve25519 signing + key agreement stored locally in macOS Keychain), `PeerAllowlistStore` (`~/Library/Application Support/Heliora/Peers/allowlist.json`), one-time 6-digit PAKE-style `PairingHandshake` with 120-second TTL and 5-attempt cap, and `EncryptedSessionCipher` (mutual Ed25519/X25519 authentication + ChaCha20-Poly1305 with strictly monotonic nonces and replay protection).
- **Scintora-Style Find, Compare, Allow Pairing UI:** Added `CrossNetworkCoopLobbyPanel` and `PeerPairingPanel` with 3-step Find -> Compare (4 astronomy symbols + 6-digit number) -> Allow pairing, explicit peer permission selection, one-click Revoke, LAN-only mode, and Legacy LAN peer toggle (default off).
- **Ordered LAN-First Fallback, Interpolation & Reconnect:** Added `OrderedFallbackResolver` (LAN Bonjour 3s -> last LAN 2s -> Tailscale 5s -> Manual on port 47820), `RemoteShipInterpolator` (100 ms interpolation, bounded 250 ms extrapolation, median RTT, adaptive 20/10 Hz send rate), `ReconnectStateMachine` (30s retry window with authoritative resync), and `SharedDirectorCue` for synchronized Demo Director sessions.
- **Shared Exploration & Tours:** Added 6 non-combat Co-Op Exploration Challenges (`CoopChallengeEngine`), 5-chapter offline Guided Tour (`GuidedTourState`), local `FlightLogStore` with Postcards, and `SkyEventsCalendar` merging Jovian and Solar System sky events.
- **Extended Metal Benchmark Harness:** Added `--extended` and `--format json|csv` to `--benchmark-metal` via `BenchmarkCatalog`, covering all 8 core scenes plus 9 extended scenes with clock-mode classification.

### Changed

- **Cached Structure Shadow Pass Descriptor:** Cached `MTLRenderPassDescriptor` in `Renderer.drawStructureShadow` to eliminate per-frame descriptor allocation.

## 1.14.0 Jovian System Realism & M1 Performance Pass (build 21)

Physically accurate Jovian System showcase with enhanced 9.925-hour zonal-wind Jupiter atmosphere, anticyclonic Great Red Spot detail, faint ring visibility, UV-tinted polar aurora ovals, 9.6-degree magnetically tilted volumetric Io plasma torus, Galilean 1:2:4 Laplace orbital resonance, real ephemeris-computed shadow transits/eclipses/transits/occultations with an Upcoming Jovian Events HUD and Demo Director preset, plus a targeted Apple Silicon M1 performance pass (pre-cached Metal pipelines, cached render pass descriptors, view-frustum culling, and live RAM/terrain-cache/p95 telemetry). Earlier flight recordings continue to replay bit-identically.

### Added

- **Jovian System Realism:** Added `JovianSystem` computing Jupiter's 9.925-hour sidereal rotation, Galilean 1:2:4 Laplace orbital resonance (Io, Europa, Ganymede, Callisto), 9.6-degree magnetically tilted Io plasma torus geometry, and chronological `upcomingEvents` (shadow transits, disk transits, Jupiter eclipses, and occultations) with durations and one-click HUD jump.
- **Enhanced Jupiter Atmosphere, Polar Aurora Ovals & Io Plasma Torus (Metal):** Upgraded `gasGiant` (`Heliora.metal`) with turbulent NEB/SEB rust-umber belts, blue-grey equatorial festoons, Juno-inspired slate-blue polar cyclones, and a sharper anticyclonic Great Red Spot with trailing wake; tuned Jupiter's 9.6-degree UV-tinted polar aurora ovals; added `torusVertex`/`torusFragment` (`Rings.metal`) rendering the volumetric S+/S++/O+ Io plasma torus peaking at 5.90 R_J with Jupiter sphere occlusion and Io-phase ribbon brightening.
- **Jovian System HUD & Demo Director Preset:** Added the blurred-glass `JovianSystemHUDPanel` (Dark & Light) displaying live rotation, torus tilt, 1:2:4 Laplace resonance, view switcher (*GRS & Aurora*, *Shadow Transit*, *Io Torus*), and clickable Upcoming Jovian Events list, plus the `Jovian System` preset in Demo Director.
- **Jovian System r3 Polish (build 19):** Scaled the Great Red Spot to about 16,000 × 12,000 km at 22° S while keeping its brick/salmon colour and System III rotation, and reframed the shadow-transit hero from the real Jupiter and Io ephemeris so Io and its sharp umbra are both clear in the main view, above the shadow card and throttle.
- **M1 Per-Frame CPU & Torus Overhead Pass (build 20):** Replaced per-frame p95 array shifts/sorts with a 60-slot ring buffer refreshed every 30 frames, removed Mach task_info footprint syscalls from the render hot loop, guarded small aurora/torus lists against filter allocations, cleared stale PassClock sample buffers on cached descriptors, raised the automatic Io plasma torus distance gate to 3.5 R_J so close polar aurora views do not raymarch an out-of-frame torus, and removed per-step trig calls from torusFragment.
- **Terrain Rock Streaming Throttle (build 21):** Capped live RockField patch generation to 4 patches per frame and skipped uncached patches behind the camera during fast low-altitude passes (such as Mars canyon low pass), reducing stones.wait() main-thread stalls without affecting still captures.
- **Jovian System r2 Polish (build 18):** Refined Great Red Spot (~22° S, ~16,000 × 12,000 km, brick/salmon anticyclone rotating with System III 9h 55m 29.7s), added backlit grazing faint-ring forward-scattering preset, heightened Galilean moon close-up procedural detail (Io sulfur/calderas, Europa red-brown lineae, Ganymede grooved terrain, Callisto crater rays), framed shadow transit with both Io and its dark umbra visible from real ephemeris geometry, synced Clock/Telescope/ISV/Orbit panels to Jovian System context, ensured zero HUD-over-planet overlap, removed leftover dock panel from Telemetry Lab with real M1 GPU benchmark p95/FPS, and gated the Io plasma torus off in Solar Orrery to restore Orrery frame pacing.
- **M1 Performance Pass & Live Budget Telemetry:** Pre-cached star/deep-sky/torus pipelines in `ScenePipelines`, cached `MTLRenderPassDescriptor` instances per render target to eliminate per-frame descriptor allocations, added view-frustum culling for distant spheres/atmospheres/auroras/rings/plasma tori, and surfaced real Mach `phys_footprint` RAM, GPU terrain cache bytes, and rolling frame p95 ms in the Telemetry Lab and `--benchmark-metal` output.

## 1.13.0 Orbit-to-Surface Frontiers, Multi-Mac Co-Op & Demo Director (build 16)

Seamless unbroken orbit-to-surface aerobraking and powered descent to Mars, Titan, Luna, and Europa surface outposts, outer-system visual expansion (Uranus & Neptune tilted rings, Triton nitrogen cryo-geysers, and hyperbolic interstellar comet 2I/2549 Borealis), multi-leg orbital-to-surface contracts with scrubbable 3D Cinema Mode flight-path replay, non-combat Multi-Mac LAN/Bonjour Co-Op flight decks with allied wingman formation, and a one-click Showcase Demo Director with narration cards and instant reset. Earlier flight recordings continue to replay bit-identically.

### Added

- **Seamless Orbit-to-Surface Atmospheric Entry, Aerobraking & Powered Descent:** Added OrbitToSurfaceEngine bridging orbital stations directly to Mars (*Jezero Ridge Outpost*), Titan (*Kraken Mare Outpost*), Luna (*Tranquillitatis Base*), and Europa (*Conamara Cryo-Post*) in one unbroken state machine, with Sutton-Graves stagnation heat flux, thermal heat-shield & ablator margin physics, Metal shock-cone plasma sheath, thermal ablation wake, retro-torch plumes, ground-effect dust kickup, and a blurred-glass entry HUD.
- **Outer-System Showcase Expansion:** Added Neptune faint Adams/Le Verrier rings and heightened Uranus 97.8-degree tilted ring visibility, Voyager 2 backlit south-polar nitrogen cryo-geysers on Triton (Hili, Mahilani, Kibu, Vodyanoy), and unbound hyperbolic interstellar visitor 2I/2549 Borealis (e = 1.62, v_inf = 25.0 km/s, cyan-teal coma, twin ion & dust tails, hyperbolic trajectory arc).
- **Multi-Leg Orbital-to-Surface Contracts & Scrubbable 3D Flight-Path Replay:** Added OrbitalSurfaceContractEngine (*Orbital Station Resupply*, *Europa Cryo-Sample Return*, *Mars Aerocapture Rescue*) and FlightReplayRecorder with a glowing Metal 3D trajectory ribbon, scrubbable timeline (0%-100%, 0.5x/1x/4x), and full Cinema Mode 2.39:1 letterbox integration.
- **Multi-Mac LAN Co-Op Flight Deck (Non-Combat):** Added native Network.framework Bonjour (_heliora-coop._tcp) local-network discovery and deterministic Codable CoopSyncFrame state sync with Pilot, Astrogator, EVA, Rover, and Wingman roles, allied ISV Horizon echelon formation rendering, zero hardcoded hostnames or IP addresses, and clean Solo Offline fallback.
- **One-Click Demo Director:** Added four curated showcase presets (*Saturn Ring Skim*, *Europa Plume Rover*, *Zero-G Station Docking*, *Mars Aerocapture*) with blurred-glass HUD narration cards and deterministic one-click Instant Reset.

## 1.12.0 Orbital Frontier, Surface Outposts & Apple Silicon Showcase (build 15)

Interactive modular orbital station construction, Zero-G 6-DOF EVA suit & safety tether physics, MLX GPU orbital rendezvous solver, low-gravity modular surface outposts across Luna, Mars, Titan, and Europa with MLX terrain-aware rover pathfinding and Adaptive Mission Director, scripted 4K-ready Autopilot Showcase Tour, deterministic Photo/Cinema Mode with Metal post-process controls, and a Live Metal GPU & MLX Compute Telemetry Lab. Earlier flight recordings continue to replay bit-identically.

### Added

- **Orbital Station Construction & Modular Docking:** Interactive `OrbitalStationBuilder` with Structural Truss, Pressurized Habitat Ring, Solar/Radiator Array, and Modular Docking Bay units, live mass/power/thermal/crew budgets, docking bay cycling, soft/hard capture states, and dynamically cached Metal PBR station meshes.
- **Zero-G EVA Suit Mode & 6-DOF Tether Physics:** Dedicated `EVASimulator` and `EVA` camera mode (Chase & Helmet Visor) with 6-DOF cold-gas thruster dynamics, Tsiolkovsky propellant/Δv tracking, elastic-damped station tether constraint, magnetic boots lock, sculpted 3D EMU spacesuit, backpack RCS puffs, and illuminated tether polyline.
- **MLX GPU Orbital Rendezvous Solver:** Batched Clohessy-Wiltshire + Hohmann two-burn orbital rendezvous solver (`MLXRendezvousSolver` via `MLXArray` with deterministic Swift CPU parity), 3D glowing approach arc with Burn 1 & Burn 2 markers, and blurred-glass guidance HUD.
- **Low-Gravity Surface Outposts & Europa Ice Frontier:** Expanded `RoverWorld` to four worlds (Luna, Mars, Titan, and **Europa — Conamara Chaos** with backlit cryovolcanic water-ice plumes), world-tuned low-gravity rover dynamics, modular Surface Habitat / Solar or RTG Power Array / High-Gain Comms Relay placement, `MLXTerrainPathfinder` GPU slope/roughness/hazard grid solver with glowing Metal safe-route ribbon, and `SurfaceMissionDirector`.
- **Autopilot Showcase Tour, Photo/Cinema Mode & Live Telemetry Lab:** Five-chapter scripted Autopilot Showcase Tour, deterministic Photo/Cinema Mode (2.39:1 letterbox, clean HUD toggle, 5 camera presets, real Metal exposure/DOF/vignette uniforms in `Finish.metal`), and a Live Metal GPU & MLX Compute Telemetry Lab reporting real device name, frame pacing, draw/instance/particle counts, MLX kernel solve timings, and resident memory footprint.

## 1.11.0 Deep Space Mastery & Apple Silicon Showcase (build 13)

Active dual-tail comet encounter, instanced asteroid belt survey clusters, next-gen Docking & Flyby camera suite with 3D Navball orbital/burn telemetry, MLX GPU 64-band live spectral scanner and aerobraking corridor HUD, multi-body articulated surface rover outposts across Luna, Mars, and Titan, procedural rover & scanner audio, and expanded Showcase Director presets. Earlier flight recordings (1.3.0 through 1.10.0) continue to replay bit-identically.

### Added

- **Dynamic Deep-Space Phenomena (Metal):** Active Comet `C/2549 Heliora` near its 0.74 AU perihelion with volumetric cyan-blue straight anti-solar ion tail, curved golden-white dust tail, and luminous coma; deterministic instanced tumbling asteroid belt clusters with sunlit specular glints and survey waypoints (`Ceres Dawn Survey`, `Vesta Rheasilvia Ridge`, `Belt Outpost 2549`); heightened backlit Enceladus south-polar cryovolcanic ice plumes and Io volcanic plumes.
- **Next-Gen Flight HUD, Navball & Camera Suite:** Live Apoapsis/Periapsis/Eccentricity and Δv burn countdown strip integrated beneath the 6-DOF 3D Navball; expanded Camera Suite adding **Docking Alignment Cam** (blurred-glass crosshair reticle with live range, closing rate, lateral offset, roll alignment, and lock status) and **Phenomena Flyby Cam**.
- **MLX Autonomous Science, Spectral Scanner & Aerobraking Intelligence:** Real-time MLX GPU 64-band reflectance/absorption spectral synthesizer and anomaly detector (`0.40–4.20 µm`, 5-component `H₂O / CH₄ / SiO₂ / Fe–Ni / CHON` unmixing, deterministic Swift CPU parity), live blurred-glass **MLX Aerobraking Corridor** HUD card (Thermal Overload vs Safe Capture vs Skip-Out), and toggleable **Metal + MLX Showcase Telemetry Drawer**.
- **Multi-Body Articulated Surface Rover & Science Outposts:** One-click deployment across **Luna** (*Mare Tranquillitatis*), **Mars** (*Jezero Ridge*), and **Titan** (*Kraken Mare Shore*), plus articulated **Core-Sample Drill** logging geological strata to the Mission Log, terrain **Elevation Profile** sparkline, and live **Rover-to-Orbit Telemetry Relay** metrics.
- **Procedural Space Audio Engine:** Added procedural `RoverServoVoice` geared wheel-motor synthesizer plus `dockingLatch` and `spectralScan` chimes and a Flight HUD mute/mode toggle button (strictly silent by default and in headless/test runs).
- **Expanded Showcase / Grand Tour Director & CLI JSON Self-Check:** Six curated 1.11.0 hero presets (`Comet Dual-Tail`, `Enceladus Plumes`, `Docking Cam`, `Titan Rover Shore`, `MLX Spectral`, `Saturn Eclipse`) with zero-truncation labels in Dark & Light modes, plus `--self-check --json` structured verification output.

## 1.10.0 Living Solar System & Deep Space Photorealism (build 12)

Orbital stations across the inner and outer system, real-time solar CMEs, multi-hop MLX mission planning with one-click autopilot execution, a visible 3D articulated surface rover with deployable science beacons, and a curated Showcase Director menu. Earlier flight recordings continue to replay identically.

### Added

- **2549 Orbital Stations, Precision Docking & Ambient Traffic:** Four new procedural 3D orbital stations (`Phobos Tether Anchor`, `Ceres Belt Station`, `Europa Iceport`, `Titan Skyhook`) joining `Meridian Orbital Dock`, `Selene Gateway`, and `Ares Spire` with rotating centrifuge rings, solar arrays, lit habitat windows, docking collars, and navigation strobes. Added ambient non-combat civilian solar-system traffic on Keplerian arcs with subtle cyan ion-drive plumes and optional transponder markers.
- **Real-Time Eclipses, Solar CMEs & Optical Effects:** Volumetric magnetic coronal filaments and animated CME shock-arch eruptions near Sol, solar-storm aurora intensification and radiation dose readouts, chromatic-safe optical solar bloom halation, and optional cockpit canopy glass frost (cryogenic landings) and thermal micro-reflections (atmospheric entry).
- **MLX Multi-Hop Interplanetary Mission Planner & Autopilot Execution:** New `Multi-Hop` planner tab computing multi-leg interplanetary itineraries (`Earth → Mars → Jupiter → Saturn`, `Earth → Venus → Jupiter`, `Earth → Mars → Ceres`, `Earth → Jupiter → Saturn`) on MLX GPU (with deterministic Swift CPU fallback), showing Δv/flight-time trade-offs, gravity-assist savings, fuel budget, and one-click Autopilot Burn Execution (`Attitude Slew → Countdown → Main Engine Burn → Coast Warp → Orbital Insertion`) with instant manual override.
- **Visible 3D Articulated Surface Rover & Science Beacons:** Procedural 6-wheel articulated surface rover rendered beside the landed ship with terrain-following suspension pitch/roll, rear-wheel regolith dust particles, night-side headlights, and toggleable Third-Person Chase / First-Person Mast cameras. One-click deployable 3D surface science beacons log local gravity, atmospheric pressure, temperature, solar elevation, and geology into the Mission Log.
- **One-Click Showcase / Grand Tour Director Mode:** Curated six-preset Showcase menu (`2549 Grand Tour`, `Saturn Ring Eclipse`, `Earth Re-entry & Aurora`, `Jupiter–Io Shadow Transit`, `Orbital Station Docking`, `Mars Surface Rover`) with smooth camera motion, concise blurred-glass caption cards, and instant manual flight takeover on any input.

## 1.9.0 Atmospheric Entry, Dynamic Worlds & Blurred-Glass Cockpit (build 11)

Falling into air, moons that erupt, and a flight deck you can work with. Flight has not changed: recordings from 1.3.0 to 1.8.0 replay to the same state.

### Added

- Entries at Earth, Mars, Titan and Venus as presets, flown with the real pull, drag and heating of each world. A card shows Mach number, dynamic pressure, heat flow, heat shield, the gas behind the shock, braking and height.
- A shock layer whose shape follows the Mach number, plasma in the colours of each world's air, a trail, and dust, sand or spray under the lift engines on landing.
- Auroras that answer to the solar wind. The wind turns with the Sun and brings fast streams and storms; the figures are shown beside the lights.
- 24,576 grains of ash and ice over the vents of Io and Enceladus, each on its own path under the moon's pull. New presets for the plumes, the auroras, and the coma and tails of 67P.
- Aerobraking in the Maneuver Planner: 12,288 arrivals at Mars, Earth, Venus or Titan solved together on the graphics chip, with the safe corridor, the band of air, the low and high points, the later passes and the speed saved. One press flies the arrival.
- Live Sweep over two passes, with a preview of the neighbouring paths around the best trip.
- Five pages for the three screens of the flight deck: Orbit, Attitude, Propulsion, Thermal-Atmo and MLX Telemetry. Click a screen, or press `[`, `=` and `]`.
- The view from the pilot's seat gives a little under thrust, braking and rough air. Settings can switch it off, and it stays off when macOS reduces motion.
- Local gravity, temperature, pressure and height of the Sun wherever the ship stands, and walks on foot or by rover around it and at the named places.

### Changed

- Panels, drawers and controls are native blurred glass, tinted so that small text stays readable over the Sun and over black space.
- Sound is off until you switch it on, with the speaker button, the `` ` `` key or Settings. All of it is worked out live; there are no recordings in the app.
- Presets are sorted into Sky, Orbits and Flights.
- Narrow windows show the scene buttons as icons, so they never cover the page names.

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
