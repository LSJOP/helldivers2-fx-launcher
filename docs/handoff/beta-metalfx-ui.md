# Beta MetalFX 2× launcher handoff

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

Internal 2026121304 retains all ten payload hashes and the same internal receipt. It checks the Steam PID and start time before and after each proof request and matches both to the Guest reply. Only internal builds record a fixed reason in the session's witness-state file. Swift transactions, 15 watcher checks, seven dispatch checks and two shell lifetime probes passed. The first launch stalled before FX at selected_image_gpt_unverified with a pending macOS removable-volume prompt. Use short runs for unresolved module, foreground and presentation checks. Qualify the integrated candidate under the [Beta.8 rules](../../BETA_DEVELOPMENT_RULES.md#fxfg-独立组件). Lifecycle, fallback, recovery and signed delivery remain unverified here.

[Signing readiness 48970643466](https://github.com/LSJOP/Proton-FX/actions/runs/48970643466) stopped because the protected revision had no reviewed approved.json. No signing job ran. Do not stage an approval until the exact component passes live acceptance.

## v1.6.1-beta.7 / 2026121103 — restricted release

The 2026-12-11 user authorization supersedes the earlier UI-only publication hold: publish the integrated preference and closed safety gate, without opening unaccepted frame generation. Reuse `dev/dot` UI `1571c11`; Proton-FX was fetched and reviewed at `794f57bb0d03898d00a6063b1dc27d8beb299331`. Its owning [P0 status](https://github.com/LSJOP/Proton-FX/blob/794f57bb0d03898d00a6063b1dc27d8beb299331/PROJECT_STATUS.md) and [acceptance handoff](https://github.com/LSJOP/Proton-FX/blob/794f57bb0d03898d00a6063b1dc27d8beb299331/docs/handoff/fxfg.md) retain failed five-minute/quality acceptance and unfinished game binding/exit statistics. Latest source is not an approved component. Do not modify that repository or repeat its bottom-layer research.

No certified custom WMTR or MetalFX payload is available. `certifiedComponentVersion` is nil and the bundled `metalfx-component-status-v1.json` records the held candidate contract and open gates. Packaging rejects an approval declaration or experimental payload. A preference, forged runtime state or host-wide FPS cannot open this gate. No user override is supplied.

The existing four cards and two detail selections are unchanged. MetalFX 2× is Beta-only, experimental and off by default. The request persists only in Beta. Enabled displays Waiting for compatible component; it does not send a control command, load a component, interrupt a game or restart FX. Unknown original/generated/final FPS stay “—”; generation rows are hidden while off. The existing attributed FX record continues to be imported only after confirmed game exit. Stable v1.6.1, its identity, trust root and feed are untouched.

## Deferred integration requirements

Actual custom component loading/unloading, dynamic on/off, reacquisition after launcher exit, automatic original-frame fallback and UI-independent generation statistics are **not implemented or accepted in this release**. This release adds no resident service or launcher dependency to the existing FX process. Do not describe its absent runtime as working frame generation.

After the component owner supplies an exact accepted artifact and immutable evidence, finish the provider through the official `--wmtr-lib` process interface. Verify ARM64/macOS/device, ABI/vendor dispatch, source/checksums/signatures and compatible input extent before loading. Never overwrite the official WMTR, Guest, Proton/JE/DXMT/Wine/FEX, game, EAC or resource/resolution settings. An existing official worker remains running; mark the request pending until the next explicit FX start. A compatible custom worker may accept atomic on/off in its private per-worker directory without restarting. Its Host owns fallback, draining and completed statistics independently of the launcher; reopening must verify exact FX/image/worker/game/session before control or display. No current schema provides accepted single-game FPS or final durable statistics, so do not invent that protocol here or import `host_aggregate_fps`.

The historical Beta.7 requirements above describe that release. Current Beta.8 acceptance follows the common Beta rules, including reuse of matching evidence and optional statistics.

## Release verification

Common process and acceptance scope: [BETA_DEVELOPMENT_RULES.md](../../BETA_DEVELOPMENT_RULES.md). This handoff retains only the MetalFX-specific gates above.

Released source `5c741ca`, v1.6.1-beta.7 / 2026121103: [CI and signing](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48781823714), [same-artifact publication](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48785386259), [Pre-release](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.7). Final signed App inventory and bilingual restricted-state UI passed. Anonymous public manifest/signature bytes match the accepted artifact. Stable remains v1.6.1.

The owner cancelled the agent-run in-place upgrade test on 2026-12-11, then independently confirmed the upgrade passed and supplied a screenshot showing Beta channel / current App 1.6.1-beta.7. Record this as user-confirmed upgrade evidence; the agent copy remained on the old build without an installation transaction. Do not repeat the test. Future Beta upgrade tests follow the common policy.

## Beta.8 ownership and current runtime boundary

Coordinate runtime, bridge investigation and launcher work with active
sessions. Keep verified installer/update/rollback work and the existing UI.
The separate component may ship bundled only after
formal signature and exact real-game and integrated acceptance. The
upstream isolated Wine companion can load and exchange synthetic
lifecycle events, but that is not game window identification, gameplay
interpolation, or a reason to enable production trust. Continue to use
original rendering when the game target or compatibility is not verified.
Reopening must restore state and control without requiring a resident
launcher; do not restart an active user session to add a component.

## Beta.8 continuation: transactions and runtime wiring (unreleased)

The Beta.8 packaging gate shares the App's `FXFGComponent` receipt and tree
validation. The separately staged input is the production-signed
`PrivateResources/FXFG/{receipt.json,payload/}`. Build preparation verifies the
input and the copied tree before putting them in the Beta.8 App; release bundle
and update archive checks revalidate the signed tree. The App's dedicated
production public-key pin is the only trust source; the signed component must
be version `0.1.0-beta.1` with `renderExtent: {"width":1920,"height":1080}`.
Stable and Beta.7 do not accept this payload. An unsigned candidate, a held
declaration on Beta.8 or an unprovisioned production key cannot yield a release.
This gate does not certify Guest compatibility, install an authorized key or
acquire the trusted input for hosted CI. The signing/source handoff and final
matched Guest/Host, game and App-lifecycle checks remain separate prerequisites.

The takeover integrated `10edb9e` and added a mandatory match between the signed manifest's `fxGitCommit` and the selected FX App's `SteamacGitCommit` in `c9baa54`. [Takeover CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48951737542) · [Exact FX build CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48952930985)

Proton-FX candidate `0894cfc` displayed real 1080p MetalFX frames in the private DEV harness. The short result averaged about 60 original and 42 generated FPS with varying midpoint throughput. The DEV ownership witness uses a test-only Guest adapter. This capture cannot qualify the current component. Beta.8 consumes the signed bundled receipt and payload with remote component updates disabled.

The b5ae5e2 architecture checkpoint below is historical. The implementation now resides in `Core/FXFGComponent.swift` and `Core/FXFGRuntime.swift`, with the existing update manager/card, AppState preference and Core launch routes as callers. It adds:

- Bounded HTTPS file-inventory downloads into private staging; hash verification before activation; immutable version directories; one nonblocking cross-process lock and an atomic pointer as the commit point. Verified existing payloads are reused. Signed revision reuse with divergent JSON is rejected. A known revision floor also prevents stale cached selection after a failed catalog write.
- A persisted transaction journal recovers an interrupted rename before selection commit. Failed downloads, integrity checks and activation preserve the old selection. Candidate validation can fall back through current, previous and bundled signed payloads; otherwise FX uses its official library. The bundle loader consumes `Resources/FXFG/{receipt.json,payload/}` only when that separately signed owner delivery exists; none is included now.
- Persistent supervisor/worker leases, process lifetimes, exact FX path, physical image identity, version/library mapping and a unique control directory. Selection and lease reservation share the transaction lock. Unknown pending launch outcomes are protected; only the already-verified idle launch path retires its matching reservation. Active workers protect their payload even if a supervisor dies. Cleanup keeps current/previous/bundled/in-use payloads and preserves unrecognized or modified trees. Interrupted transfer journals are reclaimed only after their owning process is gone.
- An eligible configured DX11 start can replace only its process argument for WMTR and supply process-only image-input/control variables. No saved FX/Guest settings or official files are replaced. Off, no key, absent/withdrawn/expired/incompatible/corrupt payload, unsupported device or unknown configured route leaves the official arguments intact. Existing workers are not restarted or hot-replaced by updates.
- Core `fxfg_host`, `fxfg_status` and `fxfg_control` adapters; the existing switch persists next-start intent and coalesces dynamic requests. Before control/display, Core verifies the selected image, exact signed FX, supervisor/worker PID lifetimes, ancestry, mapped component library and private fresh schema-1 status. A revoked/incompatible running lease requests originals where that control is verified. Reopening reacquires the disk lease; no launcher-resident service is required. Status reads happen at lifecycle/catalog/manual events, with one bounded control acknowledgement, not FPS polling. Missing/unbound rates still show “—”.
- Gameplay or uncertain runtime cancels component maintenance; startup checks wait for a trusted idle observation and remain daily/coalesced. Skipped maintenance is not replayed on each game exit. The existing Software Update card owns installation progress/retry; no new page or popup is added.

Owner alignment is explicitly with [Proton-FX 9f22328 early contract](https://github.com/LSJOP/Proton-FX/blob/9f22328aa742232ca6e422e0528ececa070baad0/docs/handoff/fxfg.md#beta8-early-launcher-integration-contract-no-accepted-package). The user confirmed that no formal production key, feed URL, accepted package or final delivery PR exists. Both production constants remain nil. No fixture key/payload is ever selected by the production adapter. Before provisioning those constants, confirm expiry encoding, archive/asset fields, package receipt layout and worker/session-generation evidence. Current isolated transport exercises signed per-file assets (`payloadBaseURL`); it is not a claim that an unagreed archive format has been delivered. FX version/build, official WMTR digest/ABI, arm64/macOS/device and Proton/graphics route remain exact compatibility gates.

Tests use a temporary private store, ephemeral fixture signing key, inert bytes and owned short-lived processes. They never execute a WMTR, touch installed apps/images or replace owner game acceptance. Covered: interrupted/cancelled/hash-failed downloads, commit failure, restart journal recovery, immutable reuse, same-revision divergence, withdrawal during download, previous/bundled fallback, live/dead lease retention, channel separation, cross-process lock exclusion, a launcher-fixture process exiting while its leased worker survives, reattachment and on/off/stale-status file control. Core compile/link and the existing service fixture are separate from real FX acceptance. Required Beta.8 use in a compatible real game remains **NOT_TESTED / BLOCKED by owner delivery**, so no transitional Beta is published.

Validation source: implementation `a24d913d9b8f24ee6b1967d92cb067619de26087`, CI whitespace correction `38d279700a0fc40857a978ba2cde962010921cb5`. [Native CI 48852796203](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48852796203) passed repository checks, all affected fixtures (including the new transaction checks), and the complete arm64 Release App build/bundle validation. Signing and publication were skipped. No real component/FX/game test is claimed.

## Independent component architecture checkpoint

The launcher-side draft is in `FXGamePerformance.swift` (`FXFGComponent`, `FXFGComponentUpdates`) and the existing Software Update card. It defines a separately signed schema-1 feed (revision/expiry/channel/revocations), independently versioned manifests, mandatory reduced Beta acceptance flags, exact FX build and official-WMTR hash/ABI, macOS/arm64/Proton/graphics/control-schema constraints, a bounded file inventory and SHA-256 checks. Tree validation rejects symlinks, extra files and path traversal. The staging installer uses fresh version directories and an atomic current/previous pointer; it never overwrites an existing version or an in-use declared version. Process launch argument construction defaults to the official path. Existing startup/manual check entrypoints share a coalesced daily component check, paused by gameplay/worker guards. All ten catalogs include the inline component item and check-error copy.

**Not a delivered component or completed independent updater.** Production key and feed URL remain nil, the old runtime certification gate remains closed, and no component is bundled. No network, install or WMTR launch is activated. The signed feed, compatibility models and staging helpers are draft owner-contract inputs, not a verified package transaction. Network payload download, trusted receipt revalidation at activation, durable leases/cleanup, bundled-version selection, rollback/revocation selection and dynamic worker reattachment/control still require implementation and end-to-end checks against the agreed owner package. No actual loading hook is wired while those guards are incomplete. The UI correctly remains waiting rather than advertising availability or an installed version.

Owner delivery required: independent signing identity and pinned feed location, signed package/file inventory and license/dependency contents, exact FX compatibility evidence, schema-1 control/instance ownership and nonresident drain/recovery semantics, and the reduced core Beta acceptance record. Full statistics/HUD are optional for Beta; unknown rates remain “—”. Do not deploy the currently held Proton-FX research candidate or create a test signing root as a production substitute.

Validation: Swift 6 arm64 existing game-performance fixture now includes signed-feed tamper/channel/expiry/revision rejection; ten-language catalog check passes. Full App/UI and hosted CI are separate gates. No new Beta or Stable release is authorized by this checkpoint.
