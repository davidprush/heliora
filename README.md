# Heliora

> **A native macOS Apple Silicon 2549 solar-system spaceflight simulator with Newtonian orbital mechanics, Metal volumetric rendering, MLX GPU science solvers, and encrypted multi-Mac LAN and Tailscale cross-network co-op.**

![Version](https://img.shields.io/github/v/release/davidprush/heliora?label=version)
![Platform](https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-000000)
![Swift](https://img.shields.io/badge/Swift-6.2%20%7C%20SwiftUI%20%7C%20Metal-F05138)
![License](https://img.shields.io/github/license/davidprush/heliora)

![Heliora 1.16.0 High-quality Earth atmospheric entry in Dark mode](docs/screenshots/heliora-1.16.0-b29-04-high-earth-entry-dark.png)

## At a Glance

| Field | Value |
| --- | --- |
| Current Release | `v1.16.0` (build `31`) — [Changelog](CHANGELOG.md) |
| Platform | macOS 15+ (Apple Silicon / `arm64` only) |
| Stack | Swift 6.2, SwiftUI, Metal, `mlx-swift`, AVFoundation, Network.framework (userland, no Python or sudo) |
| CLI Helper | None (standalone GUI app with deterministic showcase & render launch flags) |
| Local Data | `~/Library/Application Support/Heliora/` |
| License | MIT (see [LICENSE](LICENSE), [NOTICE](NOTICE), and [LICENSES/](LICENSES/)) |

## Why Heliora

Heliora brings hard-science 2549 solar-system spaceflight directly to Apple Silicon without cloud services, external runtimes, or opaque game engines. From seamless orbit-to-surface aerobraking and 6-wheel planetary rovers to live MLX spectral analysis and zero-config Bonjour LAN co-op, every frame, trajectory, and shader runs natively on your Mac. Heliora is strictly offline-first: it makes zero internet requests, collects zero telemetry, and contains no hardcoded hostnames, IP addresses, or private fleet data.

## Features

### New in 1.16.0: Adaptive Quality, Expeditions & Photo Mode

- **Hardware-Based Graphics & Adaptive Quality:** **Settings → Graphics** offers Automatic, Essential, Balanced, High, and Classic quality tiers, plus Custom adjustments. Automatic chooses a tier for the Mac's hardware and lowers render scale when frames exceed their budget. High renders at full resolution with 16-step atmospheres; frame-rate caps of 30, 60, and 120 fps and automatic pacing are available.
- **Guided Exploration Expeditions:** Three guided expeditions — *Earth to the Moon*, *Mars Descent*, and *Saturn's Backlit Rings* — record completed objectives in the Flight Log. **Exit & Restore Flight** returns to the flight in progress before the expedition. In encrypted co-op, expedition start, completion, and exit cues are shared with paired Macs.
- **Photo Mode:** Adjust the field of view from 25° to 90°, choose **Hide HUD**, and frame the image as **Full Frame** or **2.39:1**. **Save Clean PNG** writes a local PNG without private metadata to `~/Pictures/Heliora Photos/`, and **Save Postcard** adds a postcard to the Flight Log. In co-op, Photo Mode freezes only the local camera.
- **Live Sweep Status & Smooth Rendering:** The live transfer sweep shows sweep status and the active solver, and discards stale results. All frame-path Metal render and compute pipelines are registered and prewarmed before flight, with a persistent Metal binary archive and per-tier terrain streaming and sweep update rates.

### Jovian System (1.14.0)

- **Realistic Jupiter & the Galilean Moons:** Jupiter's 9.925-hour rotation drives zonal-wind belts, a brick-and-salmon anticyclonic Great Red Spot, faint rings, and UV-tinted polar aurora ovals. Io, Europa, Ganymede, and Callisto follow the Galilean 1:2:4 Laplace resonance, with detailed close-up surfaces, while the volumetric Io plasma torus follows Jupiter's 9.6° magnetic tilt.
- **Jovian System HUD & Events:** Switch between *GRS & Aurora*, *Shadow Transit*, and *Io Torus*, or jump from the blurred-glass Light/Dark HUD to upcoming shadow transits, disk transits, eclipses, and occultations computed from real ephemerides.
- **Apple Silicon Performance & Telemetry:** Pre-cached Metal pipelines, cached render pass descriptors, view-frustum culling, and throttled terrain rock streaming reduce frame-time spikes. Telemetry Lab and `--benchmark-metal` report RAM, GPU terrain-cache usage, and rolling frame-time p95. Earlier flight recordings continue to replay bit-identically.

### Exploration, Flight & Science

- **Cross-Network Co-Op & Shared Exploration:** Encrypted Co-Op over Tailscale and LAN uses mutual authentication, Find → Compare → Allow pairing, and one-click revocation, with a Shared Demo Director, non-combat exploration challenges, and local Flight Log postcards.

- **Seamless Orbit-to-Surface Entry & Descent:** Unbroken state machine from orbital stations to surface outposts on Mars (*Jezero Ridge*), Titan (*Kraken Mare*), Luna (*Tranquillitatis*), and Europa (*Conamara Chaos*), complete with Sutton-Graves heat-flux physics, Metal shock-cone plasma sheaths, thermal ablation wakes, and retro-torch landing plumes.
- **Multi-Mac LAN Co-Op Flight Deck:** Native `Network.framework` Bonjour (`_heliora-coop._tcp`) local discovery and deterministic `CoopSyncFrame` sync across Pilot, Astrogator, EVA, Rover, and Wingman roles with allied *ISV Horizon* formation flight and instant Solo Offline fallback.
- **One-Click Demo Director:** Five curated deterministic showcases (*Jovian System*, *Saturn Ring Skim*, *Europa Plume Rover*, *Zero-G Station Docking*, *Mars Aerocapture*) with blurred-glass narration cards and one-click Instant Reset.
- **Outer-System & Interstellar Phenomena:** Backlit Neptune and 97.8° Uranus ring systems, Voyager 2 south-polar nitrogen cryo-geysers on Triton, active Comet C/2549 Heliora, and unbound hyperbolic visitor *2I/2549 Borealis* (`e = 1.62`, `v_inf = 25.0 km/s`).
- **On-Device MLX GPU Solvers:** Real-time 64-band `0.40–4.20 µm` Spectral & Anomaly Scanner, MLX Aerobraking Corridor solver, and multi-leg interplanetary Maneuver Planner with porkchop plots and gravity-assist savings.
- **3D Flight-Path Replay & 2.39:1 Cinema Mode:** Scrubbable glowing Metal 3D trajectory ribbon (`0.5x / 1x / 4x`) paired with widescreen Cinema Mode and procedural spatial audio.


### Opening Expeditions, Photo Mode & the Co-Op Lobby

On the Flight Deck, use the **Exploration Expeditions**, **Photo Mode**, and **Cross-Network Co-Op Lobby** buttons under the camera row. The same panels open from the menu bar and from keyboard shortcuts:

| Feature | Menu | Shortcut | Flight Deck button |
| --- | --- | --- | --- |
| Exploration Expeditions | **Explore → Exploration Expeditions** | ⌥⌘E | **Exploration Expeditions** |
| Photo Mode | **View → Photo Mode** | ⌥⌘P | **Photo Mode** |
| Cross-Network Co-Op Lobby | **Flight → Cross-Network Co-Op Lobby** | ⌥⌘L | **Cross-Network Co-Op Lobby** |

The Co-Op Lobby opens as a centered overlay on the Flight Deck, above the other panels. Press **Esc** or click the **×** in the upper-right corner of the lobby to close it. Closing the overlay does not disconnect from the co-op session. On narrow windows, the camera toolbar wraps onto two rows so that the side panels remain fully visible.

## Screenshots

Screenshots are 2560×1600 (2x Retina). The Co-Op Lobby was captured from build 31; Expeditions and Photo Mode were captured from build 30 and are unchanged in build 31 at this size; Settings and the Earth-entry scene are unchanged from build 29. The live-sweep preset does not show the Flight Deck buttons.

| Exploration Expeditions (Light) | Settings Graphics Tiers (Dark) |
| --- | --- |
| ![Heliora 1.16.0 Exploration Expeditions (Light)](docs/screenshots/heliora-1.16.0-b30-02-expeditions-light.png) | ![Heliora 1.16.0 Settings Graphics Tiers (Dark)](docs/screenshots/heliora-1.16.0-b29-01-settings-graphics-dark.png) |

| Photo Mode (Light) | Live Transfer Sweep Status (Dark) |
| --- | --- |
| ![Heliora 1.16.0 Photo Mode (Light)](docs/screenshots/heliora-1.16.0-b30-03-photo-mode-light.png) | ![Heliora 1.16.0 Live Transfer Sweep Status (Dark)](docs/screenshots/heliora-1.16.0-b29-05-live-sweep-dark.png) |

| Encrypted Co-Op Lobby with Demonstration Crew (Light) |
| --- |
| ![Heliora 1.16.0 Encrypted Co-Op Lobby with demonstration crew (Light)](docs/screenshots/heliora-1.16.0-b31-06-coop-lobby-light.png) |

## Requirements & Installation

### Download the DMG (Recommended)

1. Download `Heliora-1.16.0-build31.dmg` and `Heliora-1.16.0-build31.dmg.sha256` from [Releases](https://github.com/davidprush/heliora/releases/latest).
   The SHA-256 of the 1.16.0 build 31 DMG is `ea072dcfe873566eb29c2c883211285dcaaf6b1ca1d10aa914554c7da0e718bb`.
2. Verify the checksum and drag `Heliora.app` into `/Applications`:
   ```zsh
   shasum -a 256 -c Heliora-1.16.0-build31.dmg.sha256
   open Heliora-1.16.0-build31.dmg
   ```
3. Launch **Heliora** from `/Applications`. Because releases are ad-hoc signed, use Right-Click → **Open** on first launch if macOS prompts.

### Build from Source

```zsh
swift build -c release -j 2
swift test -j 2
./scripts/build_dmg.sh
```

## Quick Start & Usage

1. Open **Heliora** and click **Presets** or **Showcase** in the top-left bar to launch any Demo Director preset (*Jovian System*, *Saturn Ring Skim*, *Europa Plume Rover*, *Zero-G Station Docking*, or *Mars Aerocapture*).
   Expected result: choosing **Jovian System** opens the Jovian showcase, where the Jovian System HUD shows Jupiter's rotation, the Io plasma torus tilt, the Laplace resonance, and upcoming Jovian events.
2. Open **Settings → Graphics** and leave **Quality Tier** on **Automatic**, or choose **Essential**, **Balanced**, **High**, or **Classic**. Expected result: Settings shows the active tier and resolution scale for your Mac.
3. Use `W A S D Q E` for attitude, `↑ / ↓` for throttle, `Space` for SAS hold, `Tab` to cycle targets, `, / .` for time warp, and `C` to cycle cameras (*Chase*, *Orbit*, *Cockpit*, *Docking*, *EVA*, *Rover*, *Flyby*).
4. To check the installed app from the terminal:
   ```zsh
   /Applications/Heliora.app/Contents/MacOS/Heliora --self-check --json
   ```
   Expected output: JSON containing `"version": "1.16.0"`, `"build": 30`, and `"status": "passed"`.
5. To verify the headless simulation and orbital test suite from the terminal:
   ```zsh
   swift test -j 2
   ```
   Expected output: `HelioraTests` orbital, MLX solver, entry physics, quality tier, expedition, photo export, replay, and co-op tests finish with `0` failures (456 tests executed for 1.16.0 build 31; some environment-specific tests are skipped).

## Architecture & Repository Layout

Heliora separates headless physics, GPU math, Metal rendering, audio, input, and SwiftUI views into seven SwiftPM targets:

```text
heliora/
├── Package.swift              # Swift 6.2 manifest (macOS 15+, arm64, mlx-swift)
├── Sources/
│   ├── HelioraCore/           # Orbital mechanics, Jovian system, entry physics, contracts, replay, LAN co-op frames
│   ├── HelioraMLX/            # MLX GPU spectral scanner, aerobraking corridor & maneuver sweeps
│   ├── HelioraMetal/          # Metal shaders, planetary relief, rings, plumes, plasma & 3D ribbons
│   ├── HelioraAudio/          # Procedural AVFoundation thruster, cockpit & ambient synthesis
│   ├── HelioraInput/          # Keyboard, mouse & flight-control state mapping
│   ├── HelioraUI/             # SwiftUI Flight Deck, Solar Orrery, Planner, Atlas, Engineering & Settings
│   └── HelioraApp/            # Thin macOS app entry point & launch flags
├── Tests/HelioraTests/        # Unit & simulation verification suite
├── Resources/                 # Procedural textures, sky catalog & app icon assets
├── scripts/                   # build_dmg.sh, make_relief.py, make_sky.py
├── docs/                      # Landmarks, renderer evaluation, roadmap & upcoming tests
│   └── screenshots/           # Curated Retina Light/Dark release screenshots
├── CHANGELOG.md               # Release history through 1.16.0
├── CONTRIBUTING.md            # Development, testing & privacy rules
├── GROK_CONTEXT.md            # Structured technical orientation for AI coding agents
├── LICENSE                    # MIT License
├── NOTICE                     # Third-party attribution summary
└── LICENSES/                  # Full third-party license texts
```

## Configuration

- **Appearance:** Follows macOS System Light/Dark by default; switchable in **Settings**.
- **Graphics:** In **Settings → Graphics**, choose Automatic or a specific quality tier, and adjust resolution scale, atmosphere quality, bloom, anti-aliasing, frame-rate cap, and compute backend. Existing graphics settings migrate from 1.15.0.
- **Photos:** Photo Mode saves clean PNG images to `~/Pictures/Heliora Photos/`.
- **Cross-Network Co-Op:** Optional encrypted co-op with explicitly paired Macs over LAN or Tailscale; paired peers are stored in `~/Library/Application Support/Heliora/Peers/`.
- **LAN Co-Op:** Disabled until toggled in the Flight Deck co-op sheet; advertises only on the local network via Bonjour (`_heliora-coop._tcp`) with zero external endpoints.
- **Local Data & Reset:** Saves, replay logs, and preferences live in `~/Library/Application Support/Heliora/` and `~/Library/Preferences/com.heliora.app.plist`. Remove both and `/Applications/Heliora.app` to uninstall cleanly.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for coding standards, test requirements, and public-privacy rules.

## Roadmap & Acknowledgments

- **Next-Version Testing:** See [Next-Version Tests](docs/NEXT_VERSION_TESTS.md) for the benchmarks and co-op test carried over from 1.16.0.
- **Documentation:** [Changelog](CHANGELOG.md), [Landmarks](docs/LANDMARKS.md), [Metal 4 Evaluation](docs/METAL4-EVALUATION.md), and [Roadmap](docs/ROADMAP-2.0.0.md).
- **Planned:** Expanded deep-space contract chains, additional surface rover biomes, and multi-station logistics choreography.
- **Acknowledgments:** Built with Apple's native `mlx-swift` and Metal frameworks. See [NOTICE](NOTICE) and [LICENSES/](LICENSES/) for full third-party license attributions.

## License

Licensed under the [MIT License](LICENSE). See [NOTICE](NOTICE) and [LICENSES/](LICENSES/) for inherited third-party licenses.
