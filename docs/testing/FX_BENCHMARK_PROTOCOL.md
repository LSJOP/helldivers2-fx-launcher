# Shared FX game benchmark and compatibility evidence

This protocol applies to Proton-FX, FXFG and HD2FXNative development, not to every edit or release gate. Reuse valid evidence if the relevant binaries and conditions are unchanged. Do not run extra Beta.8 game tests. An unavailable measurement is **N/A**, not zero, a GPU-completion count, or an inferred value.

## Beta.9 scope and run plan

Compare complete solutions on the same isolated FX 1.11.0 environment, using DX11 at 1920×1080 with MetalFX OFF:

| Arm | Compatibility tool | Graphics path |
|---|---|---|
| A (reference) | Proton-FX | DXMT |
| B | SteamMac D3DMetal | Apple D3DMetal through the official FX path |

This is not a backend-only variable: the compatibility tools differ. Use matching graphics preset and individual settings, FPS cap, host/guest allocation, display resolution/refresh, window mode, scene, route, and launcher state. Verify actual selected tool, renderer and DX11; do not infer them from labels. Use an identical warm-up and fixed single-player bridge route (standing, movement, camera turn); preplan equal subwindows so the route can be repeated. Ordinary comparison uses 120 valid seconds per arm. Retain failures/interruption independently; never concatenate around them. Repeat a suspect arm only for a concrete confound. Evaluate FPS, frame pacing, resources, compatibility and image correctness together.

Use an already available isolated test environment. Do not overwrite Beta.8, change VM allocations, modify game/EAC, or test multiplayer. Confirm official FX 1.11.0, Rosetta, official Proton 11.0 ARM64 and a legitimately user-supplied/local Apple D3DMetal.framework before B. Protect the original Prefix and saves; never redistribute the framework. Validate DXMT/WineMetal/WMTR compatibility separately. Any necessary MetalFX regression is separate from the OFF comparison; no D3DMetal + MetalFX, DX12, higher resolutions, UI integration or Beta.9 publication in this work.

## Canonical record and exports

Keep one versioned UTF-8 JSON record per trial or the same objects as JSONL. Reference immutable raw evidence by identifier/path and SHA-256. Export Markdown (review) and CSV (long-term comparison) from that record; do not manually transcribe numbers. Convert existing evidence without rerunning it. Exports render missing values as N/A. Record unrounded values and explicit units; round only for display. Do not publish private paths, identifiers, logs or footage. Keep start/end and each source window; redact or normalize when sharing externally.

Record: test ID; actual timestamp; hardware, unified memory and macOS; HD2FXNative version/build; FX version/build and executable identity; SteamOS and game version; Proton/compatibility tool, DX API, renderer and component versions/commits/hashes; game and display resolutions, refresh, quality preset/settings, CPU and VM memory, FPS cap, MetalFX, launcher running/exited/reopened, fullscreen/windowed, scene and scripted route; warm-up and valid duration, observation source and window IDs, raw evidence and interruption reasons. Unchanged environment details may reference an immutable prior environment record.

### Standard performance table order (A, B, B minus A)

1. Original average FPS; 2. actual presented FPS; 3. median FPS; 4. minimum FPS; 5. maximum FPS; 6. 1% low; 7. mean frame time; 8. P99 frame time; 9. longest frame time; 10. stutter counts; 11. CPU mean; 12. GPU mean; 13. host peak memory; 14. guest peak memory; 15. swap delta; 16. valid duration.

FPS = accepted count divided by elapsed valid seconds. Label the count stream (source rendered, original presented, generated presented, all presented); never mix definitions between arms. For timestamp streams, sort distinct positive timestamps, retain raw/duplicates independently, derive adjacent intervals only within the same contiguous segment, and use the declared interval stream for timing metrics. Median FPS is 1000 / median interval in ms. 1% low is 1000 divided by the mean of the slowest ceil(1% × interval count) intervals. P99 uses nearest rank. Min/max use complete nonoverlapping 1 s bins from valid-window start, retaining genuine zero-count bins only when the receipt collector remained healthy. Count intervals strictly >50 ms and >150 ms (nested thresholds), and give events/minute if comparing different durations. Report FPS, ms, %, GiB and seconds. CPU must state the sampled scope and whether core utilization is summed. GPU must state the actual data source. Report host and guest memory separately; do not sum shared memory or report it as dedicated VRAM. Swap delta = end minus start. Compute B relative to A only for equivalent observations and nonzero A. If stock FX statistics and FXFG receipts differ in definition, report separate values, not a merged comparison.

### Supplemental MetalFX table (OFF, ON)

GPU-rendered FPS; original presented FPS; generated presented FPS; deduplicated actual presented FPS; actual presentation uplift; original FPS change; original and generated presented counts; achieved multiplier (deduplicated presented count / original presented count for the same valid window); generation compute time; fallback count; additional GPU usage and host memory; valid duration. Actual uplift is relative to OFF, not the achieved multiplier; report separately. Count generated/original frames only if there is reliable actual display evidence with valid timestamps and a known frame role. An explicit OFF run with verified interpolation inactivity can report 0 generated frames, not unknown measurements. Do not force original FPS to 60. Keep launcher lifecycle conditions separate.

### Compatibility (A, B)

Record Steam launch, EAC, bridge entry, movement, camera control, menus and scene changes, rendering, audio, stability, confirmed process exit and crash/freeze/fallback during play. Game errors confined to requested exit do not invalidate measurements or block acceptance. Each status is passed, partial, failed, blocked, not tested, or not applicable, with evidence or reason. A failed compatibility arm cannot be treated as a performance result. Unverified metrics are not release blockers by themselves.

## Report generator

Run the canonical Proton-FX `scripts/fx_benchmark_report.py INPUT --format markdown|csv|json|jsonl` separately for each desired export; use the same input each time. INPUT accepts one trial object, a one/two-object JSON list, or one trial per JSONL line. For a pair, put the reference first. Required top-level fields are `schema: 1`, `id`, and `started_at`. Supply `comparison_conditions` and `valid: true` only when conditions are verified and the trial has no invalid interval. Include actual environment, component identities, interruptions, and evidence references in the same JSON record. For each metric in `performance` or `metalfx`, an observed entry is an object with a number `value`, provenance `source`, named `definition`, comparable `window` class, and immutable `evidence` reference. Omit an unavailable entry or set it to null. Compatibility entries contain `status` and `evidence` (or reason). The exporter preserves the input in JSON/JSONL and will not create metrics from unrelated events, or compare unsupported, unmatched, or differently sourced values. Synthetic parser fixtures are not game evidence.

### FX 1.11.0 evidence boundaries

For a DEV comparison, use the existing signed worker binding with `PROTON_FX_BETA9=dxmt` or `gptk` and the same profile on verification. GPTK requires `PROTON_FX_D3DMETAL` pointing to the local signed Apple framework. Keep FXFG off. Check the game settings separately from the FX window size. Verify the game process and libraries. A Neptune context for a driver query alone is insufficient.

If the managed DXMT shadow root hides Proton 11, stop Steam after confirming DEV ownership, account, Cloud and backup. Use the launcher repository's `docs/testing/stage-dev-d3dmetal.sh` in the authenticated DEV Guest. This runs the vendor boot script against the real private Steam root once. Verify the current boot marker again after starting Steam. Keep the SteamMac prefix separate and restore the previous mapping and launch options after testing.

Preserve each 30 s FX window separately. The vendor [FrameMeter](https://github.com/fxgl/steamac/blob/v1.11.0/host/launcher/Sources/steamac-vm/GameStats.swift) excludes intervals above 1 s from its histogram and reports inverse bucketed P99 as “1% low”. Keep this distinct from the slowest-one-percent mean. Do not pool rounded percentiles, substitute whole-session statistics for the bridge route, or count scanout flushes as displayed frames. Keep a post-window exit failure visible even if the measurement itself completed.

### Beta.9 FXFG follow-up · 2026-12-14

See Proton-FX docs/testing/beta9-fx111/metalfx.md, .csv and .json on research/beta9-fx111-baseline. Declare comparison_axis=metalfx only for OFF then ON with the same runtime_stack and matched conditions. Keep the stock DXMT run separate. The internal FX 1.11.0 pairing guard was fixture-tested. The live worker used the retained Beta.1 installation and a precursor dispatcher. Signed App deployment, one-click switching and fault recovery remain unverified. Steam removal or an outer zero exit code alone cannot establish normal game exit.

### Beta.9 visual quality check

See Proton-FX docs/testing/beta9-fx111/README.md and quality.json for the separate 1080p bridge captures. Fast near-field pans exposed visible breakup. The optional guard frequently returns to originals, so the original 116.75 FPS result does not apply to that build. The launch-layer verifier now accepts the complete alternate sealed layer only with the pinned installed Beta.1 inventory. DEV fx_launch_layer passed with the actual Steam mapping. The signed application deployment and one-click UI remain unverified.
