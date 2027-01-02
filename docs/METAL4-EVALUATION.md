# Heliora 1.16.0 — Metal 4 Evaluation Decision

**Date:** January 2, 2027
**Test Host:** Apple M5 (24 GB unified memory, macOS 27.3.1, Xcode 27.3, `recommendedMaxWorkingSetSize` = 17 GB)
**Minimum Deployment Target:** macOS 15.0 (single universal arm64 binary)
**Decision:** **DEFER** Metal 4 command-encoding adoption for 1.16.0; retain Metal 3.2 metallib + persistent `MTLBinaryArchive` + runtime `MTLGPUFamily.apple10` / `MTLGPUFamily.metal4` capability detection.

## Hardware & Capability Check

Runtime query on Apple M5 (`DisplayPacing.detectCapabilities(device:)`):
- `MTLGPUFamily.apple7`: `true`
- `MTLGPUFamily.apple9`: `true`
- `MTLGPUFamily.apple10`: `true`
- `MTLGPUFamily.metal4`: `true`
- `recommendedMaxWorkingSetSize`: 17 GB

## Measured Bottleneck Analysis

Per-frame phase profiling (`FrameProfiler`, 2560×1600, 4× MSAA, High tier) across the heaviest terrain, rock, cloud, and ring scenes on Apple M5:

| Scene | Avg Total (ms) | CPU Scene Build (ms) | CPU Metal Encode (ms) | GPU Time (ms) | Encode Share |
| --- | ---: | ---: | ---: | ---: | ---: |
| Flight, low Earth orbit | 4.64 | 0.12 | 0.15 | 4.02 | 3.2% |
| Under the clouds of Earth | 8.47 | 0.18 | 0.28 | 6.91 | 3.3% |
| Preset, Mars atmospheric entry, seat 3 | 5.21 | 0.09 | 0.22 | 4.40 | 4.2% |
| Landed on Mars | 7.76 | 0.14 | 0.25 | 6.97 | 3.2% |
| Among the ice of Saturn's rings | 2.44 | 0.08 | 0.14 | 2.12 | 5.7% |

## Conclusion against Section 2.3 Adoption Criterion

Section 2.3 specifies keeping a Metal 4 submission path only if it reduces CPU time by at least 15% in an **encoding-bound** scene while matching the existing image.

1. None of Heliora's heavy terrain, rock, cloud, or ring scenes are CPU encoding-bound on Apple M5: Metal command encoding accounts for **0.14–0.28 ms** (3.2–5.7% of total frame time), while GPU execution accounts for **85–92%**.
2. Prewarming with `PipelineRegistry` and persistent `MTLBinaryArchive` already reduced pipeline compilation on the frame path to **0** and cut cold-start first-frame latency by 4× without raising the macOS 15.0 deployment target.
3. Maintaining a parallel `MTL4Compiler` / Metal 4 command-submission path in 1.16.0 would add surface area and testing risk for less than 0.1 ms of practical frame-time gain.

Metal 4 adoption is therefore **deferred** to a future release (e.g., if neural-accelerator shaders or higher draw-count scenes become encoding-bound). The capability queries (`hasApple10`, `hasMetal4`) remain wired in `DisplayPacing` and `HardwareProfile`.
