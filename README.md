# Heliora

> **A native macOS Apple Silicon 2549 solar-system spaceflight simulator with Newtonian orbital mechanics, Metal volumetric rendering, MLX GPU science solvers, and multi-Mac LAN co-op.**

![Version](https://img.shields.io/github/v/release/davidprush/heliora?label=version)
![Platform](https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-000000)
![Swift](https://img.shields.io/badge/Swift-6.2%20%7C%20SwiftUI%20%7C%20Metal-F05138)
![License](https://img.shields.io/github/license/davidprush/heliora)

![Heliora 1.14.0 Jupiter Great Red Spot and polar aurora in Dark mode](docs/screenshots/heliora-1.14.0-b21-01-jupiter-grs-hero-dark.png)

## At a Glance

| Field | Value |
| --- | --- |
| Current Release | `v1.14.0` (build `21`) |
| Platform | macOS 15+ (Apple Silicon / `arm64` only) |
| Stack | Swift 6.2, SwiftUI, Metal, `mlx-swift`, AVFoundation, Network.framework (userland, no Python or sudo) |
| CLI Helper | None (standalone GUI app with deterministic showcase & render launch flags) |
| Local Data | `~/Library/Application Support/Heliora/` |
| License | MIT (see [LICENSE](LICENSE), [NOTICE](NOTICE), and [LICENSES/](LICENSES/)) |

## Why Heliora

Heliora brings hard-science 2549 solar-system spaceflight directly to Apple Silicon without cloud services, external runtimes, or opaque game engines. From seamless orbit-to-surface aerobraking and 6-wheel planetary rovers to live MLX spectral analysis and zero-config Bonjour LAN co-op, every frame, trajectory, and shader runs natively on your Mac. Heliora is strictly offline-first: it makes zero internet requests, collects zero telemetry, and contains no hardcoded hostnames, IP addresses, or private fleet data.

## Features

### New in 1.14.0: Jovian System

- **Realistic Jupiter & the Galilean Moons:** Jupiter's 9.925-hour rotation drives zonal-wind belts, a brick-and-salmon anticyclonic Great Red Spot, faint rings, and UV-tinted polar aurora ovals. Io, Europa, Ganymede, and Callisto follow the Galilean 1:2:4 Laplace resonance, with detailed close-up surfaces, while the volumetric Io plasma torus follows Jupiter's 9.6° magnetic tilt.
- **Jovian System HUD & Events:** Switch between *GRS & Aurora*, *Shadow Transit*, and *Io Torus*, or jump from the blurred-glass Light/Dark HUD to upcoming shadow transits, disk transits, eclipses, and occultations computed from real ephemerides.
- **Apple Silicon Performance & Telemetry:** Pre-cached Metal pipelines, cached render pass descriptors, view-frustum culling, and throttled terrain rock streaming reduce frame-time spikes. Telemetry Lab and `--benchmark-metal` report RAM, GPU terrain-cache usage, and rolling frame-time p95. Earlier flight recordings continue to replay bit-identically.

- **Seamless Orbit-to-Surface Entry & Descent:** Unbroken state machine from orbital stations to surface outposts on Mars (*Jezero Ridge*), Titan (*Kraken Mare*), Luna (*Tranquillitatis*), and Europa (*Conamara Chaos*), complete with Sutton-Graves heat-flux physics, Metal shock-cone plasma sheaths, thermal ablation wakes, and retro-torch landing plumes.
- **Multi-Mac LAN Co-Op Flight Deck:** Native `Network.framework` Bonjour (`_heliora-coop._tcp`) local discovery and deterministic `CoopSyncFrame` sync across Pilot, Astrogator, EVA, Rover, and Wingman roles with allied *ISV Horizon* formation flight and instant Solo Offline fallback.
- **One-Click Demo Director:** Five curated deterministic showcases (*Jovian System*, *Saturn Ring Skim*, *Europa Plume Rover*, *Zero-G Station Docking*, *Mars Aerocapture*) with blurred-glass narration cards and one-click Instant Reset.
- **Outer-System & Interstellar Phenomena:** Backlit Neptune and 97.8° Uranus ring systems, Voyager 2 south-polar nitrogen cryo-geysers on Triton, active Comet C/2549 Heliora, and unbound hyperbolic visitor *2I/2549 Borealis* (`e = 1.62`, `v_inf = 25.0 km/s`).
- **On-Device MLX GPU Solvers:** Real-time 64-band `0.40–4.20 µm` Spectral & Anomaly Scanner, MLX Aerobraking Corridor solver, and multi-leg interplanetary Maneuver Planner with porkchop plots and gravity-assist savings.
- **3D Flight-Path Replay & 2.39:1 Cinema Mode:** Scrubbable glowing Metal 3D trajectory ribbon (`0.5x / 1x / 4x`) paired with widescreen Cinema Mode and procedural spatial audio.

## Screenshots

| Jupiter Great Red Spot & Polar Aurora (Light) | Io Shadow Transit (Dark) |
| --- | --- |
| ![Heliora 1.14.0 Jupiter Great Red Spot and polar aurora in Light mode](docs/screenshots/heliora-1.14.0-b21-01-jupiter-grs-hero-light.png) | ![Heliora 1.14.0 Io shadow transit across Jupiter in Dark mode](docs/screenshots/heliora-1.14.0-b21-02-shadow-transit-dark.png) |

| Io Shadow Transit (Light) | Jovian System HUD & Upcoming Events (Dark) |
| --- | --- |
| ![Heliora 1.14.0 Io shadow transit across Jupiter in Light mode](docs/screenshots/heliora-1.14.0-b21-02-shadow-transit-light.png) | ![Heliora 1.14.0 Jovian System HUD and upcoming events in Dark mode](docs/screenshots/heliora-1.14.0-b21-03-shadow-transit-hud-dark.png) |

| Jovian System HUD & Upcoming Events (Light) |
| --- |
| ![Heliora 1.14.0 Jovian System HUD and upcoming events in Light mode](docs/screenshots/heliora-1.14.0-b21-03-shadow-transit-hud-light.png) |

## Requirements & Installation

### Download the DMG (Recommended)

1. Download `Heliora-1.14.0.dmg` and `Heliora-1.14.0.dmg.sha256` from [Releases](https://github.com/davidprush/heliora/releases/latest).
2. Verify the checksum and drag `Heliora.app` into `/Applications`:
   ```zsh
   shasum -a 256 -c Heliora-1.14.0.dmg.sha256
   open Heliora-1.14.0.dmg
   ```
3. Launch **Heliora** from `/Applications`. Because releases are ad-hoc signed, use Right-Click → **Open** on first launch if macOS prompts.

### Build from Source

```zsh
swift build -c release
swift test
./scripts/build_dmg.sh
```

## Quick Start & Usage

1. Open **Heliora** and click **Presets** or **Showcase** in the top-left bar to launch any Demo Director preset (*Jovian System*, *Saturn Ring Skim*, *Europa Plume Rover*, *Zero-G Station Docking*, or *Mars Aerocapture*).
   Expected result: choosing **Jovian System** opens the Jovian showcase, where the Jovian System HUD shows Jupiter's rotation, the Io plasma torus tilt, the Laplace resonance, and upcoming Jovian events.
2. Use `W A S D Q E` for attitude, `↑ / ↓` for throttle, `Space` for SAS hold, `Tab` to cycle targets, `, / .` for time warp, and `C` to cycle cameras (*Chase*, *Orbit*, *Cockpit*, *Docking*, *EVA*, *Rover*, *Flyby*).
3. To verify the headless simulation and orbital test suite from the terminal:
   ```zsh
   swift test
   ```
   Expected output: all `HelioraTests` orbital, MLX solver, entry physics, replay, and LAN co-op frame serialization tests pass with `0` failures.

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
├── docs/screenshots/          # Curated Retina Light/Dark release screenshots
├── CHANGELOG.md               # Release history through 1.14.0
├── CONTRIBUTING.md            # Development, testing & privacy rules
├── GROK_CONTEXT.md            # Structured technical orientation for AI coding agents
├── LICENSE                    # MIT License
├── NOTICE                     # Third-party attribution summary
└── LICENSES/                  # Full third-party license texts
```

## Configuration

- **Appearance:** Follows macOS System Light/Dark by default; switchable in **Settings**.
- **LAN Co-Op:** Disabled until toggled in the Flight Deck co-op sheet; advertises only on the local network via Bonjour (`_heliora-coop._tcp`) with zero external endpoints.
- **Local Data & Reset:** Saves, replay logs, and preferences live in `~/Library/Application Support/Heliora/` and `~/Library/Preferences/com.heliora.app.plist`. Remove both and `/Applications/Heliora.app` to uninstall cleanly.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for coding standards, test requirements, and public-privacy rules.

## Roadmap & Acknowledgments

- **Planned:** Expanded deep-space contract chains, additional surface rover biomes, and multi-station logistics choreography.
- **Acknowledgments:** Built with Apple's native `mlx-swift` and Metal frameworks. See [NOTICE](NOTICE) and [LICENSES/](LICENSES/) for full third-party license attributions.

## License

Licensed under the [MIT License](LICENSE). See [NOTICE](NOTICE) and [LICENSES/](LICENSES/) for inherited third-party licenses.
