# GROK_CONTEXT — Heliora

> Concise, public-safe technical orientation for Grok Bot and other AI coding agents evaluating or extending Heliora.

## 1. Project Identity

- **Name:** Heliora (`com.heliora.app`)
- **Current Release:** `v1.16.0` (build `31`)
- **Platform:** Native macOS 15+ on Apple Silicon (`arm64`)
- **Language & Frameworks:** Swift 6.2, SwiftUI, Metal, `mlx-swift` (`>= 0.33.0`), AVFoundation, Network.framework.
- **Purpose:** Hard-science 2549 solar-system spaceflight simulator featuring Newtonian orbital mechanics, seamless orbit-to-surface atmospheric entry and rover exploration, MLX GPU science/maneuver solvers, 3D replay, Demo Director showcases, and encrypted non-combat multi-Mac LAN and Tailscale cross-network co-op, shared exploration challenges, guided tour, and flight log.

## 2. Target & Module Architecture

Defined in `Package.swift`:

| Target | Kind | Role |
| :--- | :--- | :--- |
| `HelioraCore` | Library | Orbital solvers, ephemeris, `OrbitToSurfaceEngine`, `OrbitalSurfaceContractEngine`, `FlightReplayRecorder`, and `CoopSyncFrame` LAN protocol. Compiled with `-O` even in debug. |
| `HelioraMLX` | Library | GPU-accelerated 64-band spectral scanner, aerobraking corridor solver, and multi-hop maneuver sweeps via `mlx-swift`. |
| `HelioraMetal` | Library | Metal renderer for planets, volumetric rings, cryo-geysers, comet tails, plasma entry sheaths, stations, rovers, and 3D replay ribbons. |
| `HelioraAudio` | Library | Procedural AVFoundation engine for torch drives, RCS, atmospheric rumble, and cockpit cues. |
| `HelioraInput` | Library | Keyboard, mouse, and camera/flight control state handling. |
| `HelioraUI` | Library | SwiftUI 6-tab workspace (*Flight Deck*, *Solar Orrery*, *Maneuver Planner*, *Solar Atlas*, *Ship Engineering*, *Settings*) with blurred-glass HUD chrome. |
| `HelioraApp` | Executable | Thin macOS entry point and deterministic showcase/render launch harness. |
| `HelioraTests` | Test Target | Headless physics, MLX, entry, contract, replay, and LAN frame test suite. |

### Adaptive Quality, Expeditions & Photo Mode (1.16.0)

- `Sources/HelioraCore/Systems/HardwareProfile.swift` and `Sources/HelioraCore/Systems/RenderQualityProfile.swift`: hardware detection, quality tiers, and `AdaptiveQualityController`. Preserve migration of graphics settings from 1.15.0.
- `Sources/HelioraMetal/PipelineRegistry.swift`, `Sources/HelioraMetal/DisplayPacing.swift`, `Sources/HelioraMetal/FrameProfiler.swift`, and `Sources/HelioraMetal/Terrain/TerrainRenderer.swift`: register and prewarm every frame-path render and compute pipeline, pace frames, profile frames, and apply per-tier terrain streaming budgets.
- `Sources/HelioraCore/Tour/Expedition.swift` and `Sources/HelioraUI/ExpeditionUI.swift`: three guided expeditions, flight restoration, Flight Log entries, and `ExpeditionSyncCue` over encrypted co-op.
- `Sources/HelioraUI/PhotoMode.swift` and `Sources/HelioraUI/LiveSweep.swift`: Photo Mode with metadata-free local PNG export, and live-sweep status with generation-based rejection of stale results.
- Preserve the 1.16.0 interface design. Metal 4 command submission remains deferred (`docs/METAL4-EVALUATION.md`). Outstanding tests are listed in `docs/NEXT_VERSION_TESTS.md`.
- Build 30 adds menu, shortcut, and Flight Deck button entry points through `AppModel.openDeckFeature`: Explore → Exploration Expeditions (⌥⌘E), View → Photo Mode (⌥⌘P), and Flight → Cross-Network Co-Op Lobby (⌥⌘L). Keep those shortcuts distinct from existing menu shortcuts.
- Build 31 shows the Cross-Network Co-Op Lobby as a centered overlay in `FlightDeckView`, outside the center column. Esc and the lobby's close button call `AppModel.closeCrossNetworkLobby()`, which closes only the overlay and keeps the session. The camera toolbar wraps onto two rows when a single row does not fit.

### Jovian System (1.14.0)

- `Sources/HelioraCore/SolarSystem/JovianSystem.swift`: Jupiter's 9.925-hour sidereal rotation, Galilean 1:2:4 Laplace resonance, 9.6° tilted Io plasma torus geometry, and chronological `upcomingEvents` (shadow transits, disk transits, eclipses, occultations).
- `Sources/HelioraMetal/JovianScenes.swift`, `Resources/Shaders/Heliora.metal`, and `Resources/Shaders/Rings.metal`: Jovian scenes, Jupiter atmosphere and auroras, Galilean moon detail, and the volumetric Io plasma torus.
- `Sources/HelioraUI/JovianSystemUI.swift` and `Sources/HelioraCore/Tour/DemoDirector.swift`: Light/Dark Jovian HUD with one-click event jumps and the `jovianSystem` Demo Director preset. Tests are in `Tests/HelioraTests/JovianSystemTests.swift`.
- Performance work includes pre-cached Metal pipelines, cached render pass descriptors, frustum culling, a 60-slot frame-time ring buffer, and a limit of four live RockField patches per frame. Preserve bit-identical replay of earlier flight recordings.

## 3. Data Paths & Network Boundaries

- **Application Support:** `~/Library/Application Support/Heliora/` (saved flights, replay buffers, user settings).
- **Preferences:** `~/Library/Preferences/com.heliora.app.plist`.
- **Network Boundary:** Strictly offline by default. Optional LAN Co-Op uses local-network Bonjour (`_heliora-coop._tcp`) via `Network.framework` with deterministic `Codable` `CoopSyncFrame` messages and zero hardcoded hosts or IPs.

## 4. Build, Test & Packaging Commands

```zsh
# Debug build & full test suite
swift build -j 2
swift test -j 2

# Release build (arm64)
swift build -c release -j 2

# Package ad-hoc signed DMG + SHA-256 checksum
./scripts/build_dmg.sh
```

## 5. Visual & Asset Standards

- **1.16.0 Design:** Preserve the current 1.16.0 interface; do not restyle it.
- **HUD Chrome:** Blurred-transparency dark/light adaptive HUD panels; preserve readability across System Light and System Dark appearances.
- **Screenshots:** Keep `docs/screenshots/` curated to 4–6 Retina Light/Dark images in total (including the hero). Prune superseded version folders from `docs/screenshots/` before pushing; never delete local preview folders outside the git repository.

## 6. Explicit Non-Goals

- No cloud backend, telemetry, account login, or internet multiplayer.
- No Python runtime, web views, or third-party game engines.
- No combat weapons or hardcoded local machine names/IPs.
