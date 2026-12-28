# Beta MetalFX 2× launcher handoff

## Beta.13 · VT motion texture

[Beta.13](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.13) ships at `d170214` with the unified [121401a payload](https://github.com/LSJOP/Proton-FX/commit/121401a9b8cdf5d8484314f5d6266888d118a866). The lease follows FXFG host 0.1.0-beta.3. The Guest deployment stays at 0.1.0-beta.2 with its existing digest. Keep Compatible 0.3.3-beta.2. See the [verification record](../DEVELOPMENT_STATUS.md) and roll back with the complete Beta.12 app if necessary.

## Beta.12 · launcher baseline

[Beta.12](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.12) shipped at `35c1019` (2026122802). Continue from the latest launcher `dev/dot` containing this revision. Reuse the existing launcher workflows, background observer and unified repair transactions. A3 and A4 stay independent until their results are ready to integrate. The [acceptance record](../DEVELOPMENT_STATUS.md) covers the unchanged Compatible 0.3.3-beta.2 and FXFG 0.1.0-beta.2 package, both modes, live switching and original presentation.

## Beta.11 · embedded Compatible package

[Beta.11](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.11) shipped at e33e00b (2026122801). See the [release and acceptance record](../DEVELOPMENT_STATUS.md) for the exact artifacts and limitations. Keep the published tag as the rollback point.

Use the [current delivery rules](../../BETA_DEVELOPMENT_RULES.md) and [Native update workflow](../NATIVE_UPDATES.md). The launcher authenticates the pinned Compatible build through its distribution chain. The worker lease and session nonce bind actual presentation to the game. Neither is a release authorization. Older sections below are historical evidence only. Do not provision keys, feeds or standalone components from them.

## Beta.10 · unified Compatible delivery

Released v1.6.1-beta.10 (2026122701) at cacaefc for FX 1.12.1, tail1121 core 576e13f and environment 3ff62aa. Compatible ca94f4c exports the approved fa2c5d4 archive. [Owner approval](https://github.com/LSJOP/Proton-FX/actions/runs/52078360089) and [the export](https://github.com/LSJOP/Proton-FX/actions/runs/52081834911) cover the same 34 payload files. The archived Beta.8 selector is never a second update source. A migration test used both production receipts and checked invalid Guest proof, active lease protection and idempotence.

The offline DEV Guest installed and registered Compatible 0.3.3-beta.1 in an empty tools directory. Steam Runtime 4 ran a Windows command in a fresh Prefix. An injected post-exchange failure restored 0.3.2. A subsequent upgrade retained the old directory. Reuse left the matching 61-file Beta.8 inventory intact. Missing cache entries and damaged installed components were repaired. No account data, game or Steam configuration was copied into the test homes. The App prepares the bundled prerequisites on cache miss before changing the mapping. Guest acceptance used private copies of matching prerequisites.

[Packaging and Beta signing](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52117396614) and [publication](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52121789976) passed. The exact DMG ran a solo DX11/DXMT bridge session with live UI feedback, both modes and two successful returns to original presentation. The Beta channel and signed archives were verified. An in-place update was not exercised. The App is ad hoc signed, without Apple notarization. Quality is experimental. Keep the existing limits on pan, occlusion, timestamp prediction and DXMT exit. Private evidence is under Proton-FX beta10-1121/stage7/delivery.

## Beta.8 delivery

2026-12-13 · Launcher `afaa28d`, Proton-FX `35f874e`, protected preflight `342b995`. Beta.8 bundles FXFG 0.1.0-beta.1 with Compatible 0.3.3-beta.1. Remote component updates stay disabled. Isolated trust and pinned loopback SSH have been exercised. Production remains separate.

Internal build 2026121303 reached the 1080p bridge with Host loaded, zero generated frames and no accepted target. Deployment alone does not prove Guest mappings. The saved shutdown snapshot was backgrounded. Earlier foreground receipts and the rejection stack do not identify the failing predicate. The Guest and Host use the same big-endian tag codec. Commit `011e9b2` only restored activation logs.

Internal 2026121304 retains all ten payload hashes and the same internal receipt. It checks the Steam PID and start time before and after each proof request and matches both to the Guest reply. Only internal builds record a fixed reason in the session's witness-state file. Swift transactions, 15 watcher checks, seven dispatch checks and two shell lifetime probes passed. The first launch stalled before FX at selected_image_gpt_unverified with a pending macOS removable-volume prompt. This build did not establish lifecycle, recovery or signed delivery. [Signing readiness 48970643466](https://github.com/LSJOP/Proton-FX/actions/runs/48970643466) stopped before signing.

The [Beta.8 implementation and test record](https://github.com/LSJOP/helldivers2-fx-launcher/blob/e33e00bffa1a36b82071022be680b6baa9b24553/docs/handoff/beta-metalfx-ui.md#beta8-continuation-transactions-and-runtime-wiring-unreleased) includes the superseded standalone delivery design. Use it only to interpret historical results. Current bundle verification and runtime binding live in `Core/FXFGComponent.swift` and `Core/FXFGRuntime.swift`.

## v1.6.1-beta.7 / 2026121103 — restricted release

Beta.7 shipped an experimental, default-off preference with no active generation. See the [original acceptance scope](https://github.com/LSJOP/helldivers2-fx-launcher/blob/e33e00bffa1a36b82071022be680b6baa9b24553/docs/handoff/beta-metalfx-ui.md#L27-L49) for the UI state and component limitations.

Released source `5c741ca`, v1.6.1-beta.7 / 2026121103: [CI and signing](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48781823714), [same-artifact publication](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48785386259), [Pre-release](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.7). Final signed App inventory and bilingual restricted-state UI passed. Anonymous public manifest/signature bytes match the accepted artifact. Stable remains v1.6.1.

The owner cancelled the agent-run in-place upgrade test on 2026-12-11, then independently confirmed the upgrade passed and supplied a screenshot showing Beta channel / current App 1.6.1-beta.7. Record this as user-confirmed upgrade evidence; the agent copy remained on the old build without an installation transaction. Do not repeat the test. Future Beta upgrade tests follow the common policy.
