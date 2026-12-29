# Beta MetalFX 2× launcher handoff

<a id="beta16"></a>

## Beta.16 · FX 1.14.0

Select A. [FX 1.14.0](https://github.com/fxgl/steamac/releases/tag/v1.14.0) owns the setting, per-game override, [generation and presentation](https://github.com/fxgl/steamac/blob/v1.14.0/host/launcher/Sources/CFrameGeneration/FrameGeneration.m). Use Display settings in the running FX. The launcher never sets the preference, starts a second FX for settings, or replays a legacy request. It reports the last focused state-change event only with a verified completed session. Manual OFF can be silent. Session averages and the last event have different windows. Missing role counts remain unknown.

When a focus-first 1.14.0 report omits `gfx`, require a renderer observed on a single live game process in the matching Guest boot and a matching `vm.wmtr` value. Keep all existing disk, worker, log, session and exit checks. A consent prompt or a known sharing acknowledgement after the end is not a new game. Unknown events still invalidate the record. Private acceptance disables the FX service URL and sets 8 vCPUs, 6144 MiB, 1080p and 120 Hz when these settings are unspecified. Ordinary launches leave the FX service and resource preferences to the player.

[Proton-FX 0ef583e](https://github.com/LSJOP/Proton-FX/commit/0ef583ec8f118216b2568d7cf7aed7240f5cf9c1) and [Compatible run 258](https://github.com/LSJOP/Proton-FX/actions/runs/52591458394) retain Beta.15's binaries. The new installation path pins the 1.14.0 host, layer and stock WMTR separately from the 61-file Compatible tool. It provisions no tagged variant or presenter. Both Steam VDF helper formats and Thin JE payload checks are covered. FX 1.12.1 alone can still run the frozen worker. Do not forward-port its WMTR wrapper.

M4 Pro, 8 vCPUs, 6144 MiB, same HD2 build, Compatible 0.3.3-beta.2, DX11/DXMT, 1080p at 120 Hz, 60 FPS cap. No video capture during these 30 s bridge windows. Compare complete stacks. Legacy uses the tagged measuring worker. FX 1.14.0 uses stock WMTR. Compilation pressure samples are separate.

| FX and mode | Render FPS | Positive originals + generated | Display FPS | Display 1% low | P99 / max ms |
|---|---:|---:|---:|---:|---:|
| 1.12.1 off | 59.97 | 1799 + 0 | 59.97 | 46.47 | 20.34 / 25.36 |
| 1.12.1 Performance | 59.93 | 1798 + 1798 | 119.87 | 108.00 | 8.33 / 16.67 |
| 1.12.1 Quality | 59.93 | 1798 + 1798 | 119.87 | 108.00 | 8.33 / 16.67 |
| 1.14.0 off | 59.97 | 1799 + 0 | 59.97 | 44.57 | 20.50 / 26.90 |
| 1.14.0 MetalFX | 59.93 | 1796 + 1798 | 119.80 | 65.98 | 13.94 / 20.46 |

The old worker paced frames more evenly. Two stock original receipts had zero time. A separate, loaded Metal trace estimated 13.94 ms median from the last source GPU event to display via 598 matched samples. The warm completion callback proxy was 14.03 ms. Legacy GPU-end medians were 36.87 and 37.10 ms. Timestamps differ in precision and attribution. Input latency was not measured. Legacy generation spans were 3.50 / 3.49 ms. Stock generation was estimated at 2.73 ms in the separate trace. Quality had no consistent edge over stock in the short pan, cape, occlusion and text captures. Lighting and exact poses differ. Recording under load favored stock descriptively, with different concurrent work.

Both versions released game processes after requested exit. No demonstrated improvement in exit frequency or transition stalls. DualSense rumble and nonzero microphone samples were observed locally. No multiplayer test. Independent DX12 had a loading exit, then 425 + 425 presentations in 15 s with ongoing shader work. Keep DX11 as default. Private media, trace joins and source evidence stay under the Proton-FX ignored evidence root for beta16. Do not publish them.

### Published v1.6.4-beta.16 · 2026123004

The Mac mini built [be1991b](https://github.com/LSJOP/helldivers2-fx-launcher/commit/be1991bffa0902650bc27fa5787b74a6c9caa307) in Release mode for arm64 with Xcode 27.3 (27C47). The ARM64 job in [Native CI #340](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52606424287) waited more than ten minutes and was cancelled while still queued. The Mac used the same pinned inputs. The reviewed Compatible build retains producer 1.6.1-beta.16 / 2026123001. Its signed host and 61-file tool pins did not change when the consumer moved to 1.6.4-beta.16. The internal builds 8d77aee, 2fa9c1d and 489de60 are superseded. The stopped FX display now uses the verified default disk stamp if FX has no disk preference. Launch still binds the current disk independently. [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) reused the accepted files unchanged. All 12 public assets matched their SHA-256 digests after anonymous download. The public Beta index and Ed25519 signature verified. Latest remained v1.6.4.

| Artifact | SHA-256 |
|---|---|
| DMG | `e29e51a68ae50e9bd617ca00ece4be768d0702ce376b67dded15299c0462956d` |
| Signed Beta manifest | `97ca529d8a7744fa262ebe4018981b5edfa41cd99751178597a70f9d0bde7cc5` |

Compared the installed arm64 DMG tree with the complete update ZIP and all 34 payloads. Verified the manifest using the existing Beta key. Replayed discovery with the Beta.15 updater code and a local index. No in-place Beta upgrade was performed. The application carries an ad hoc macOS signature and ten microphone usage descriptions.

A cold start from the final DMG used a private, OS-confined historical image. A prior FXFG request and Quality selection were present. The bound worker used only vendor WMTR. The authenticated game mapped untagged DXMT and WineMetal through Compatible. Verified the official controls in the same live worker, the attributed snapshot after confirmed exit and release of the private disk and listener. The game layer was 1920 × 1080 at 120 Hz. The official report used the window dimensions (1816 × 1022). The last focused ON event read 60/116 FPS. The switch was subsequently turned off. The session average was 102.5 FPS. Use this run for functional acceptance only. The final DEV record remained local. The previous internal build 2026123003 sent one test session after a sharing prompt was accepted. The logs do not identify who accepted it. Both runs had Steam Cloud launch and exit sync disabled. Keep prior test receipts and the rejected focus-first case for regression testing.

<a id="beta15"></a>

## Beta.15 · Experimental Quality and presentation

[Launcher c6f9c25](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c6f9c251724b73a4a61f72c24f94c617867cdbde) uses [FXFG 0.1.0-beta.5](https://github.com/LSJOP/Proton-FX/blob/5f7bef0fa3a7bc6b696d38219596080329548cba/docs/handoff/fxfg.md#beta15) and Compatible 0.3.3-beta.2. The only graphics code changes are local edge decisions and a redundant-work fast path in the Quality Metal library. Keep Performance, OFF, the original-frame Presenter, history reset, fallback kernels, DXMT, WineMetal and FEX unchanged. No adaptive quality downgrade was adopted.

The same M4 Pro solo bridge session used FX 1.12.1, DX11/DXMT and a 1920×1080 layer at 120 Hz. Separate 30-second Quality windows used orders 15/14 and 14/15. Both 15-second movement checks used 51 pairs of identical inputs with one side displayed. Stable high-contrast drift fell from 0.277% to 0.263% and from 0.217% to 0.202%. Thin scrolling text could regress in the controlled cases. Retain the private comparison, the unmatched windows and the six switch cycles independently of the final DMG smoke.

| Quality metric | Pair 1, 14 → 15 | Pair 2, 14 → 15 |
|---|---:|---:|
| Rendered FPS | 26.57 → 26.47 | 26.77 → 26.23 |
| Rendered 1% low | 20.28 → 20.42 | 20.66 → 19.89 |
| Original GPU end to display median, ms | 26.60 → 26.57 | 26.55 → 26.38 |
| Generation GPU median, ms | 2.972 → 2.885 | 2.970 → 2.886 |
| Generation GPU P95, ms | 3.041 → 2.908 | 2.990 → 3.097 |
| Original-only intervals | 0/797 → 0/794 | 2/802 → 6/787 |

All twelve paired five-second generation medians fell. The second candidate run recovered after two original-only bursts of length two and four. Frame time, original rendering, input latency and stability gains remain unproven. Original drawable acquisition took around 0.003 ms at the median in these Quality windows. Historical target-to-display time and the time of producer completion both contributed to the earlier latency change. A shorter WMTR polling experiment and an alternate presentation schedule had adverse results. Do not enable them.

<a id="beta15-delivery"></a>

### Published Beta.15 and verified rollback

- Build 2026122904 used Xcode 27.3 on the Mac mini. [Native CI #324](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52487705933) completed the Linux checks. The arm64 job was still queued at the local takeover and was cancelled before execution. App minimum macOS 14.0. [Compatible #256](https://github.com/LSJOP/Proton-FX/actions/runs/52486938376) supplies all 34 entries, including the macOS 26 Metal library. The app has an ad hoc signature without Apple notarization. The signed Beta manifest and the 303-entry DMG/ZIP comparison passed.
- The DEV meter and the actual DMG library were built from identical Metal source. A focused test found no differing vectors across 31,104,000 comparisons or differing post-pass RGB values across 24,883,200 pixels. The one-click launch used a private historical CoW under the inherited [DEV filesystem policy](../NATIVE_DEVELOPMENT.md#dev-disk-isolation). Both FX workers were bound to the same private disk, with only the read-only vendor layer alongside it. The post-deployment worker loaded the expected libraries and Guest modules. Both Steam Cloud events were disabled. All test processes, disk handles and the SSH listener were released.
- On the solo bridge, the Quality status counter increased by 180. Thirteen consecutive receipt batches overlapping this window had 193 intermediates strictly between the corresponding originals and two more without both neighbors inside the sample. OFF increased the positive passthrough counter by 301 and generated none. Thirteen OFF batches contained 303 positive original records at 297 distinct times, seven missing IDs and no reversed time. Batch and status boundaries differ. Preserve the failed OFF continuity check. A single deadline miss occurred across the full worker lifetime. These smoke windows are excluded from performance comparisons.
- [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) is a public pre-release. All 12 GitHub asset lengths and SHA-256 digests match the accepted files. The Beta.14 resolver verified the signed Beta.15 update with the release index and published manifests. No in-place installation was performed. DMG SHA-256 `8a587a246bacc0de7c4761f945415683f3866ca4ef77cc507a7409b04a95b9bc`. Manifest SHA-256 `d41396ac011ca21422aa2d8ed83d20b9baf2e815f26d96c5c3538848478196f1`. Retain the complete [Beta.14 app](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.14) for rollback.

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
