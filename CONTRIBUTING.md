# Contributing to Heliora

Thank you for your interest in contributing to Heliora. This guide covers development setup, architecture rules, testing expectations, and the public-privacy standards every commit must satisfy.

## Development Setup

- **Platform:** Apple Silicon Mac (`arm64`) running **macOS 15.0+**.
- **Toolchain:** Xcode / Swift **6.2+** (`swift-tools-version: 6.2`).
- **Build & Test:**
  ```zsh
  swift build -j 2
  swift test -j 2
  ```
- **Release DMG Packaging:**
  ```zsh
  ./scripts/build_dmg.sh
  ```

## Architecture & Coding Standards

1. **Strict Module Boundaries:**
   - `HelioraCore`: Deterministic orbital mechanics, atmospheric entry physics, contracts, replay recorder, and LAN co-op frame serialization. Must not import SwiftUI or AppKit.
   - `HelioraMLX`: On-device MLX GPU solvers (`mlx-swift`).
   - `HelioraMetal`: Metal render pipelines, planetary/ring/plume shaders, and 3D trajectory ribbons.
   - `HelioraAudio` / `HelioraInput`: Procedural audio synthesis and flight input mapping.
   - `HelioraUI` / `HelioraApp`: SwiftUI HUD, blurred-glass chrome, and thin macOS entry point.
2. **Offline-First & Zero Telemetry:** Never add outbound internet calls, analytics, or hardcoded hostnames/IPs. LAN co-op must use local Bonjour discovery (`_heliora-coop._tcp`) with clean Solo Offline fallback.
3. **Minimal Dependencies:** Keep third-party packages limited to `mlx-swift`. Document any license updates in `NOTICE` and `LICENSES/`.
4. **Clean Builds:** Release builds (`swift build -c release -j 2`) must compile cleanly with zero warnings.

## Testing Requirements

- Add or update unit tests in `Tests/HelioraTests/` for physics, solver, contract, replay, or protocol changes.
- Run `swift test -j 2` before submitting a PR.
- See [docs/NEXT_VERSION_TESTS.md](docs/NEXT_VERSION_TESTS.md) for tests carried over from the current release.
- For HUD or shader changes, verify 2x Retina renders in both System Light and System Dark appearances without clipped text or overlapping controls.

## Privacy & Public-Sanitization Rules

Never commit private or environment-specific data:
- No API keys, tokens, credentials, or private SSH keys.
- No real private IPv4/IPv6 addresses (use loopback `127.0.0.1`/`::1` or RFC 5737 documentation ranges such as `192.0.2.0/24`).
- No personal usernames, home-directory paths (`/Users/<name>`), real hostnames, or personal email addresses.
- Committed screenshots must contain zero EXIF metadata or private system information.

## Licensing

By contributing to Heliora, you agree that your contributions will be licensed under the **MIT License** (see [LICENSE](LICENSE)). Inherited attributions belong in [NOTICE](NOTICE) and [LICENSES/](LICENSES/).
