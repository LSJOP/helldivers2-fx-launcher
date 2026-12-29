# Beta MetalFX 2× launcher handoff

<a id="beta14"></a>

## Beta.14 · Route B

Use FXFG host 0.1.0-beta.4 from [127635e](https://github.com/LSJOP/Proton-FX/commit/127635eec3ec4494da3af9442dc71f20f45cb4ee) and [the unified package](https://github.com/LSJOP/Proton-FX/actions/runs/52368851847). Compatible 0.3.3-beta.2 and Guest 0.1.0-beta.2 retain their deployed bytes. Roll back the whole application to Beta.13 `d170214` and payload `121401a`. The change to theme image lifetimes in `38a34ec` preserves the fallback for an invalid set.

The same private M4 Pro bridge session used FX 1.12.1, DX11/DXMT and a 1080p layer at 120 Hz. The shared OFF window measured 59.73 displayed FPS. In 30-second pairs, GPU median/P95 per generation command buffer changed from 6.53/9.34 to 5.71/8.17 ms in Performance and from 6.18/8.69 to 5.95/8.59 and 6.16/8.77 to 5.83/8.48 ms in Quality. The first Quality pair ran candidate first. The two versions showed 5,379 and 5,383 verified intermediate frames across three performance windows each. No steady window showed a zero or repeated display time. Original GPU completion to display increased by 0.46–1.59 ms at the median. Input-to-display latency was not measured.

Across four separate 15-second Quality windows, 448 paired outputs shared the same input, with one side presented. Stable high-contrast edge drift above four codes fell from 0.317% to 0.261%. Among changing pixels, exact matches to either endpoint fell from 7.11% to 4.93%. These are proxies. Close occlusions, cloth and menus can still show artifacts. One candidate pan had two drawable timeouts, one zero original receipt and two original receipts at the same display time. One positive intermediate receipt lacked both verified neighbors and was excluded. Leave the original presentation deadlines and fallback in place. Do not ship measurement switches, research inputs or the experimental load controller.

### Retired candidate and scoped evidence

[Native CI #320](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52375772658) at [d2a21b4](https://github.com/LSJOP/helldivers2-fx-launcher/commit/d2a21b44a9a10472b552b72748083a084fa82145) produced internal artifact `18086380762` and signed update `18087631451`. The signature, file hashes, 303 application entries and 34 payload files were verified. The full update ZIP SHA-256 is `33c36877600220994f29f962d7ee759f24f964d6ce6b4a9859ed7ca77145570a`. Keep the remote source pinned until the authorized release completes.

The DMG application ran with isolated settings. In a separate cold start on a private copy of the historical DEV disk, the FX worker loaded the exact embedded Host and Metal library. That earlier two-part check did not exercise one-click FX startup. Before admission, a focus change correctly kept generation off. On the foreground ship scene, all 241 Performance and 247 Quality intermediate displays in the enabled windows were strictly bracketed. Six and two more were already in flight during shutdown. The last ones appeared 93.65 and 23.72 ms after the respective requests. The continuous display stream recorded 912 originals and 496 intermediates. The epoch-filtered counter recorded 494. In each mode one receipt crossed the first disabled batch. The settled OFF windows showed 69 and 72 originals, zero generated displays. Control, game, worker and private disk were released. The selected settings matched although the whole settings file digest changed in the retired copy. Steam Cloud stayed disabled.

Hidden launcher footprint medians at 60–80 seconds were 154.56, 153.38, 154.14 and 154.02 MiB on Beta.11 through Beta.14. The older 69.47 MiB difference spanned different workload histories. The Beta.13 and Beta.14 CPU means were 1.615% and 2.259% of one core, each dominated by a single one-second interval. A preliminary HOME-only check touched the Beta preference file. Recorded deployment and graphics choices matched. The prior window state could not be reconstructed. Follow-up sampling restricted preference writes and confirmed unchanged preference hashes. No reduction in application footprint or CPU is established.

<a id="cold-isolation"></a>

### Disk selection incident and corrected one-click acceptance · 2026-12-29

A preflight helper in the temporary launcher profile could read the copy and could not read the original. That check did not cover the Launch Services handoff. FX opened the original disk and its modification time changed. The launcher reported an SSH error. FX exited on request. The launcher, worker, listener and disk handles were released. No lease or new game process was observed. The pre-launch copy is read-only. Six local save files, two Steam cache files, game settings, the title manifest, cloud index and three host preference files matched it or their recorded hashes. Steam evaluated local state with Cloud disabled. No transfer was observed. The entire disk was not compared.

A harmless argument receiver got both disk options through ordinary `open` and no arguments under the temporary restricted profile. Retire that profile. Resume only where FX cannot access the original disk even if all launch options disappear. Use a fresh writable historical copy for the one-click bridge, real display, OFF and exit check. Archive #320 as evidence only. The replacement build 2026122903 retains the original component binding and existing release authorization. Private evidence is in the FXFG worktree under `.local/evidence/beta14/live/incident.md`.

### Published candidate

[Beta.14](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.14) ships [4db62d3](https://github.com/LSJOP/helldivers2-fx-launcher/commit/4db62d36641ab7f587b97f53d2806e7b4efe1feb), build 2026122903. The hosted arm64 pool ran out of capacity. The alternate queue was cancelled before a runner started. The Mac mini produced the final arm64 Release using Xcode 27.3 (27C47) and the locked component artifact. The installer and full update carried the same 303 application entries. The public manifest binds the exact commit. Verification covered the 12 GitHub digests, both checksum lists, public download requests, Beta Ed25519 and discovery by the previous client.

The first DEV policy also prevented Foundation from replacing the heartbeat and then the localized launcher switches. Those attempts proved no generated display. A separate connection timeout occurred before game launch. Only the user-specific staging names for `status.json`, `enabled` and `quality` were allowed on the destination volume. The three bundle names used across ten localizations were tested without a disk. Default images and aliases remained inaccessible after complete argument loss. The test declined a missing default keychain prompt for this copy without changing the login keychain.

The accepted run started with FX off and an independently bound historical CoW, including the normal launcher restart into the bundled host. The actual worker held only the writable test image and the read-only system layer. Build 27243501 loaded the four pinned DX11/DXMT and WineMetal files. A foreground 1920×1080 solo-bridge interval gained 180 positive generated presentations in 3.035 s. After dashboard OFF settled, native positive receipts advanced by 294 in 3.055 s and the generated counter stayed fixed. These are smoke checks. Do not use those windows for rate comparisons. Guest exit, worker and proxy shutdown, closed disk handles, Steam Cloud protection and the unchanged preference digests were checked. Private evidence remains under `.local/evidence/beta14/containment` in the FXFG tree. The original play image was never used during the corrected checks. Whole-disk equivalence after the original incident remains unknown.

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
