# Shared FX game benchmark and compatibility evidence

Use this protocol for affected launcher and Proton-FX work from `v1.6.4-beta.17`. Follow the [acceptance matrix](../../BETA_DEVELOPMENT_RULES.md#开发与验收) and [DEV disk isolation](../NATIVE_DEVELOPMENT.md#dev-disk-isolation). Beta.16 retains its [original comparison and handoff](../handoff/beta-metalfx-ui.md#beta16).

## Choose the smallest relevant check

- Documentation and rules require consistency checks only. Compile UI changes and inspect affected views. Use targeted automation for ordinary functionality. None requires a game benchmark by default.
- For graphics runtime changes use about 30 valid seconds of solo play on the affected route in FX 1.14.0 or later. Verify the game process, actual tool, renderer and playable scene. Default to DX11 + DXMT. Select DX12 for affected work or a specific comparison.
- For official MetalFX image quality use 15–30 seconds of comparable motion. Inspect fast turns, character outlines, cape, near occlusion, newly revealed detail, high-contrast edges and scrolling HUD text. Capture matched views or short clips when useful. Frame rate alone cannot establish image quality.
- Use matching prior evidence first. Combine compatible checks and count a qualifying run toward the single Beta release smoke test. Choose a matched control only for claims that require a comparison. No fixed route matrix, unsupported FX, custom FXFG, frozen research, five-minute or multiplayer runs in routine acceptance.
- Expand only for major shared architecture changes, critical dependency upgrades, reproducing an actual failure or a Stable release. Keep failed attempts and partial windows identifiable. A launch failure supplies no gameplay FPS. Never join windows across interruptions. Verify exit through actual process and resource release. Preserve locks on uncertainty. Ignore game errors confined to a requested exit.

## Canonical record and exports

Keep one scoped record in existing evidence. Reference unchanged environment details and prior results instead of copying them. Record the source and build, FX, game build, renderer, relevant components, display and game resolutions, refresh, graphics settings, cap, resource allocation, scene, focus and valid duration. Distinguish evidence from fixtures, probes and live sessions. For comparisons match conditions, document differences and avoid attributing a whole-stack result to one component. Protect user settings and personal data. Retain raw measurements privately. Generate only requested or useful exports.

## Timing and resource definitions

Collect only affected metrics. Use the same definition in each comparison. Report missing or unattributable values as **N/A**.

- FPS is the accepted count over valid seconds. Separate source rendering, displayed originals, displayed generated frames and total displayed frames. Use unique positive display timestamps with a known role for attributed counts. Keep zero, duplicate or missing receipts separately. Report zero generated frames only when inactivity is verified. A setting, submitted frame or completed GPU command cannot prove display.
- Compute adjacent frame intervals within a continuous segment. Median FPS is 1000 divided by the median interval in ms. For 1% low divide 1000 by the mean of the slowest `ceil(0.01 × interval count)` intervals. Use nearest-rank P99. For min/max use complete one-second bins including genuine zero-count bins only when collection remained healthy. Label alternative vendor definitions explicitly. Do not pool rounded percentiles.
- For MetalFX comparisons distinguish gain relative to OFF from the displayed-to-original ratio within one window. Keep generation GPU cost, pacing, fallback and original GPU-completion-to-display latency separate. Identify inferred timing and uncertainty. Measuring input latency requires input events and corresponding output. A last focused FX status snapshot and an entire session average have different scopes.
- Identify CPU process scope and core accounting, GPU source, host and Guest memory and swap delta. Do not add overlapping shared memory counters. Avoid capture overhead in timed performance comparisons.

## Historical experiments

The [original Beta.9 protocol](https://github.com/LSJOP/helldivers2-fx-launcher/blob/be1991bffa0902650bc27fa5787b74a6c9caa307/docs/testing/FX_BENCHMARK_PROTOCOL.md) preserves the FX 1.11.0 setup, GPTK procedure, full table definitions and export commands for interpreting earlier results. These experiments remain frozen.

### Beta.9 FXFG follow-up · 2026-12-14

See Proton-FX docs/testing/beta9-fx111/metalfx.md, .csv and .json on research/beta9-fx111-baseline. The original comparison_axis=metalfx applied to OFF then ON with the same runtime_stack and matched conditions. Stock DXMT was separate. The internal FX 1.11.0 pairing guard was fixture-tested. The live worker used the retained Beta.1 installation and a precursor dispatcher. Signed App deployment, one-click switching and fault recovery remain unverified. Steam removal or an outer zero exit code alone cannot establish normal game exit.

### Beta.9 visual quality check

See Proton-FX docs/testing/beta9-fx111/README.md and quality.json for the separate 1080p bridge captures. Fast near-field pans exposed visible breakup. The optional guard frequently returns to originals, so the original 116.75 FPS result does not apply to that build. The tested launch-layer verifier accepted the complete alternate sealed layer only with the pinned installed Beta.1 inventory. DEV fx_launch_layer passed with the actual Steam mapping. The signed application deployment and one-click UI remain unverified.
