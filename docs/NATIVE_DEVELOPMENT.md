# Native development / Native 开发指南

## Cloud and Mac collaboration

Continue launcher work from the latest `dev/dot` under the [Stable development rules](../BETA_DEVELOPMENT_RULES.md). Preserve [Stable and Beta roles](../AGENTS.md#permanent-stable-and-beta-release-roles) and the existing Stable integration process. Each Codex session uses a separate assigned worktree. Check the implementation, commits, parallel work, current status and relevant research. Coordinate GPU, DEV and build resources. Read historical reports only when needed. Protect ongoing acceptance, user edits and release artifacts.

Update and rollback target only the initiating absolute App bundle and validated file identity, never any neighbor sharing its name or Bundle ID. Cross-channel controls open an exact installation or a standalone DMG and do not run the updater. Leave existing manual test copies intact when in-place migration cannot be proven safe. Acceptance scope and historical channel isolation follow [shared development rules](../BETA_DEVELOPMENT_RULES.md); preserve the existing automated installer safeguards.

Use the signed DMG or verified, reassembled canonical target for [DEV acceptance](NATIVE_UPDATES.md#product-identity). Keep its original name and verify it with `python3 -IB native-app/checks/bundle_name_checks.py --app "$app"` before direct execution. The historical transfer ZIP is only an input to old installers.

## FX discovery and environment maintenance

Follow the repository's [FX discovery, environment records and release size rules](../AGENTS.md#target-credentials-and-ui). Verify startup discovery separately from Guest maintenance. A restart fixture should cover restored rows, multiple installations with the same version, a returning installation, a partial scan and stable selection. For a configured launch, report actual discovery counts, Guest scans, full checks, deployments and SSH calls separately from FX boot and SteamOS readiness. Do not rerun multiplayer for changes limited to these paths.

After explicit launch or Check Environment, reuse healthy receipts, restore only a verified environment change, and continue the existing task after bounded recovery. For supported migrations use the existing component and mapping transaction. Preserve deliberate choices and recover the original mapping on failure. Verify the current endpoint and physical disk again before reusing scoped credentials. A boot refresh discards live proof and reauthenticates to the verified scope. Keep progress tied to real work and report verified repair separately from a healthy check.

## Dashboard telemetry and Stable CI

Use the AppState-owned memory and network monitors. Save each dashboard detail selection independently and render history only for the visible Memory or Network detail. Capture official FX session provenance at dispatch and read the completed GameStats record after confirmed exit. Use bounded delayed reads, reject uncertain attribution and preserve the previous valid record. Keep the bounded memory usage history on the existing adaptive sampler. Keep five-second probe buckets in one 720-slot buffer and roll network metrics over the current path in a fixed five-minute window. The persisted time-range preference only filters the chart. Missing and inconclusive UDP results remain gaps. A network route or probe-target change starts a new metrics segment.

Use the selected FX and authenticated SteamOS connection for Guest evidence. Read IPv6 on the connection event and before or after writes as required. Treat mixed runtime values explicitly. Reuse the four-setting transaction, snapshot and rollback. IPv4 UDP STUN is the sole resident network quality probe. Reuse the approved node socket for one request per five seconds. Use the mapped exit for offline GeoIP, use sequential distance-ordered fallback, and keep Guest network checks advisory and on demand. Coalesce UI refresh into the sampler. IPv6 only reads or changes SteamOS local configuration.

Use the shared SteamOS user-session gate before setup, Proton changes or launch. The authenticated command checks the bound boot and waits only on demand. Switch progress comes from the transaction, and rollback must be verified before launch is unlocked.

Native CI routes static, localization and architecture tests from the changed files and cancels obsolete builds in the same lane. A marketing-version bump on `dev/core` prepares unsigned Stable DMG and ZIP assets from the reviewed public component modules. Use the signed draft verifier and promotion workflow for publication. The operator signs with the existing update key when there is no hosted signing key.


## GitHub Actions

Use existing Native CI workflows and [shared Actions rules](development/ACTIONS_MAINTENANCE.md). Check only documentation consistency for rule and documentation changes. Compile UI changes and inspect affected views. Use targeted automation for ordinary behavior. Keep existing safety and integrity coverage. Reuse matching evidence for unchanged stages. Route by actual impact, including changes to a proposed merge result. The current workflow may still schedule broader work. Trim redundant jobs and compilation during scoped CI maintenance.

Only dispatch `package=true` when a new hosted arm64 candidate is needed. Reuse the exact verified package when available. Preserve DMG mount and copy checks, bundle signature, archive paths, checksums and [channel-specific signing](NATIVE_UPDATES.md). Match the dependency lock, Xcode version, architecture and component inputs for cache reuse. Follow the shared policy for artifact retention and ARM64 fallback.

When the affected behavior needs a live check, use the Mac for FX and Guest setup, gameplay, local profiling, captures or installed updater behavior. CI covers isolated cases.

### CI review · 2026-12-04

The review of `2c32007` recorded duplicate branch and PR jobs and unnecessary tooling work on documentation changes. Preserve the independent signed-release verifier and checks for genuinely different merge results.

按 [AGENTS.md](../AGENTS.md) 的入口接续，当前开发状态、分支和源码用于确认本次范围。

## Source and build

- 启动器从最新 `dev/dot` 接续，使用已分配的工作树。正式版候选在 `dev/core` 固定输入，验收后另行授权从 `main` 发布。暂停 Beta 迭代。临时分支须用户事先授权，保留其他会话的工作。
- 当前为 Swift Native Core，CoreSnapshot/legacy-script 保留历史，不重新引入 Python Bridge。
- Apple Silicon / macOS 14+、完整 Xcode、Python 3 检查工具及固定 Sparkle SPM。使用 `bash native-app/script/build_and_run.sh --build-only` 仅编译。
- Release 命令及签名流程见[更新指南](NATIVE_UPDATES.md)。

## FX 1.10 upstream evidence

The historical investigation compared FX 1.9.17 with [1.10.0](https://github.com/fxgl/steamac/compare/v1.9.17...v1.10.0) and [1.10.1](https://github.com/fxgl/steamac/compare/v1.10.0...v1.10.1), pinned to 1.10.1 / `62e3371f3a`. These findings explain earlier installations. From `v1.6.4-beta.17`, the minimum is FX 1.14.0. Check the actual interfaces of later releases.

- Host/SSH: the host VM process, the loopback forward and the guest-ready state are different boundaries. [Network.swift](https://github.com/fxgl/steamac/blob/v1.10.1/host/launcher/Sources/steamac-vm/Network.swift) starts gvproxy with a selected positive SSH port or `-1` for off. Do not infer a live forward from preferences or classify a missing bound listener as a failed FX process.
- Steam: [steam-client](https://github.com/fxgl/steamac/blob/v1.10.1/guest/layer/usr/lib/steamac/steam-client) creates a sign-in marker and may restart Steam from sign-in to Frame. Verify the selected host, same guest boot and current user's Steam process and log independently. A warm SSH master, active user service or historical log alone is not enough. Environment-only work does not have to wait for Steam's network login.
- Rendering: [steam-dxmt-tool](https://github.com/fxgl/steamac/blob/v1.10.1/guest/layer/usr/lib/steamac/steam-dxmt-tool) builds separate thin compatibility tools from stock Proton and layer-provided DXMT/WineMetal. Stock Proton is not automatically a DXMT tool. Preserve custom mappings and never replace a working FEX/Proton or infer ABI compatibility from the FX version. Detect the vendor-sealed thin-tool reconciliation contract before managed JE DX11 setup. Use its x86-64 builder on verified Proton-JE inputs in a separate managed tool and prefix; do not patch the JE source or force a change to Proton-FX. The isolated Mac test found that the signed FX 1.10.1 layer runs its graphics hook as Steam’s ExecStartPre, with no separate steamac-gfx-path.service. Only stop or scope a standalone unit when that unit is actually loaded; always verify Steam is stopped before changing mappings. Preserve the legacy behavior when its unit exists. [1.10.1](https://github.com/fxgl/steamac/releases/tag/v1.10.1) changes DXMT render-thread exit, not SSH authentication.
- Resource ownership: the upstream [memory policy](https://github.com/fxgl/steamac/blob/v1.10.1/host/launcher/Sources/steamac-vm/MemoryReclaim.swift) is already pressure/idle-aware; [WMTR shader storage](https://github.com/fxgl/steamac/blob/v1.10.1/wmtr/src/wmtr_store.m) is managed by FX. Launcher reclamation drops only its own inspection plan. Do not introduce a duplicate guest cache, GPU release or shader deletion scheme. The FX 1.10.1 manual control FIFO is an opt-in debug interface that also accepts synthetic input and Guest events; do not enable or discover it in production solely for memory reclamation. Keep automatic FX pressure handling separate, and report observed memory/exit metrics without calling them Swap release.
- Earlier Mac acceptance tracked the forward, login, environment check, DX11 launch and exit separately. Do not repeat unsupported-version tests.

## FX owns resource allocation

Do not emit CPUS, RAM or Guest GPU-budget overrides from direct launch, first-run setup, Check Environment, Proton switches or a graphics restart. Keep the user’s FX settings domain on restart; filter old launcher CPU/RAM flags and GPU command-line tokens when replaying historical receipts. Neither performance application nor old restore receipts may write FX CPU or memory preferences. The host memory view and host-owned inspection-cache reclamation remain read-only with respect to Guest resources.

Use an existing isolated development image or a bounded APFS copy-on-write test clone; never reassign the normal install’s disk, repair production data or implicitly activate a separate test instance. A successful SSH/sudo challenge, Steam process detection, accepted launch dispatch, actual renderer and visible gameplay are separate acceptance results. Only report the evidence collected.

## Logs and failure reports

Show the current filtered log in descending order with native text selection. Appending a record cannot destroy a selection or reading position. Export the full session in chronological order. Reports lead with operation, stage, reason and outcome, followed by existing evidence and the failing task’s log excerpts in chronological order. Never contact FX, the Guest, or the network to fill report fields. Keep redaction on every output. Treat unexecuted and unverified evidence separately from failure.

## Fast Development Mode

### DEV disk isolation

Use the [shared DEV procedure](https://github.com/LSJOP/Proton-FX/blob/dev/core/docs/environment/isolation.md) for all FX-capable test runs. Keep the historical pre-test copy read-only and use a fresh independently bound writable copy. Pin the accepted app, FX publisher, executable, private home, physical file, device, canonical path and layer. Do not alter the play image, its permissions, mounted volume or FX defaults to stage a test.

Start the signed test launcher by direct exec within a verified inherited filesystem policy. Permit the selected private image and the signed read-only layer only. Use a separate FX home with no bootable default. Bind the private launcher root and required device/inode before startup. These constraints can only veto the normal selection. For both ordinary and graphics starts, launch the verified FX binary with a structured argument array. Launch Services can discard [arguments](https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration/arguments) and [environment](https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration/environment) for restricted callers.

Use harmless markers to check direct startup, missing or repeated parameters, wrong paths and identities, aliases, replacement, unauthorized fallback and denied read and write in descendants. A check against the actual play disk is forbidden. Stop before boot if any check fails. Open-file and authenticated Guest checks remain necessary after boot. Do not accept separate app and game runs as an end-to-end cold launch.

Consult the [compatibility policy](COMPATIBILITY.md), [successful environment](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md) and [known regressions](acceptance/KNOWN_ISSUES.md) where relevant. Preserve the internal IDs of required components. Version actual payload or contract changes independently of the App. Keep old JE records for recovery. Verify feature coverage before retiring a redundant selector and its deployment logic.

- 按[验收矩阵](../BETA_DEVELOPMENT_RULES.md#开发与验收)选择受影响项。文档及规则只查一致性。UI 编译并核对受影响界面，普通功能做针对性自动化。
- 图形运行链路变化按[实机协议](testing/FX_BENCHMARK_PROTOCOL.md)进行约 30 秒单人验证，官方 MetalFX 画质改动单独观察 15–30 秒。核对实际加载的组件与场景。复用有效结果，长稳和多人不在常规范围。
- 复用条件匹配的现有证据。分别记录夹具、真实 FX/Guest、到达舰桥、音频和多人结果。保留凭据、数据、许可、反作弊、完整性和相关安全验证。更新链路专项见[发布指南](NATIVE_UPDATES.md#current-release-policy--发布规则)。

## Theme and interface sound work

Use the existing development checkout, not a second worktree or a packaging run. Read the [theme/audio asset rules](development/THEME_AND_SOUND.md) and maintain a scoped Mac acceptance record. Validate rendering, playback policy and real audio separately. Do not rerun a full game acceptance suite for presentation-only changes. Before publishing, resolve the art and adapted-mark redistribution record (replace unapproved assets instead of waiting for visual review) and compare the actual matching release artifacts; local Debug size is not a DMG estimate. Never upload a reviewed snapshot or an ancestor with prohibited artwork; use the established native CI signing and exact-artifact publish gates.

## State, credentials and recovery

SwiftUI pages use one AppState, TaskManager and Swift Native Core services; the historical JSONL Python Bridge is not the current runtime. Views do not construct remote commands. Refresh reads local metadata. Use explicit identity-bound operations for Guest checks and repair. The setup and launch workflow reuse verified inspection plans while the same task or recent verified Guest boot applies. Explicit full checks and component changes obtain fresh evidence.

FX selection observes the installed executable, the configured or actually opened SteamOS image, and the verified local endpoint. A stopped VM waits for an external start or a separate launch action. For explicit connection/check/launch, reuse an exact authenticated session or a valid scoped AES-GCM record before the signed FX credential interface. Verify SSH and needed sudo before saving; a definite rejection allows at most one official refresh before mutation or dispatch. Unsupported, malformed, denied or timed-out provider replies are not credentials. Identical GPT GUIDs alone do not establish disk identity. Keep automatic connection separate from deployment and launch; follow [the permanent requirements](../PRODUCT_REQUIREMENTS.md) for recovery and manual entry.

### Read-only game observation on app relaunch

[AppState](../native-app/Stores/AppState.swift) captures the originally selected FX root and file identity once. After ordinary Host discovery, it consumes at most one attempt if either animation switch is enabled, the same installation is still selected, runtime remains unobserved, and no task, launch, or environment operation competes. Preview/smoke runs skip it. The brief wait is for the local Core lane, not a polling loop against FX or SteamOS.

[Core](../native-app/Core/NativeCoreService.swift) first uses the observe-only credential-target snapshot for the running original FX. Reuse an already authenticated observation if available. Otherwise only an existing scoped encrypted SSH record may be used: pin the exact executable, disk identity/GUID, settings revision, supervisor and listener; [SSHTransport](../native-app/Core/SSHTransport.swift) checks the previously trusted host key with strict checking before submitting the saved secret. Check endpoint/master continuity and the actual SteamOS account and boot identity before accepting game-process evidence. No credential provider or refresh, new/changed key trust, sudo, environment check, Steam operation, Guest mutation or retry. On failure retain unknown state, the runtime guard and the saved secret; do not infer idle. Successful observation returns to the same existing monitor at 3 s running or 10 s idle, without an immediate duplicate query. This is source behavior; continuous-frame animation and pause/recovery still require real Release evidence.

- Configuration: `~/Library/Application Support/Helldivers2FXLauncher/settings.json`. The editor records the revision, preserves existing unknown fields and backs up before atomic replacement.
- Native diagnostics/reports: `~/Library/Application Support/Helldivers2FXLauncher/native`. Original Core recovery records can also be stored below the selected old launcher directory.
- Enter the shared SteamOS password only in Settings. SSH and sudo authenticate separately using controlled stdin or PTY. An optional SSH key passphrase stays in session memory. Keep secrets out of arguments, environment, reports and screenshots.
- The existing AES-GCM store saves a verified shared credential scoped to its SteamOS image/account and channel under Application Support. SSH host identity and live authorization are verified independently.
- Rejected or forgotten values are not silently reused; storage errors remain visible. Neither old script credentials nor signing keys are migrated or deleted. Restoring saved data does not prove a live authenticated session.
- Preferences contain non-secret options/metadata. Language and appearance preferences persist; standard macOS menu language may require restart.
- Cancellation does not force-stop already started FX/Steam/game processes and cannot prove that an in-flight transaction was unwritten. Inspect actual state and retained recovery records before retry/restore. Never restore Guest changes while gameplay is active.

## Evidence and limits

The earlier recorded dedicated FX 1.9.4 environment reached the main menu/controllable ship with explicit user confirmation on 2026-11-03. This is separate from current GUI-action acceptance, other FX versions, performance validation, independent EAC acceptance, ground missions and multiplayer. Fresh connection testing was blocked by another running FX copy; no instance was forcibly terminated.

Historical task-queue acceptance included nine inference checks and 35 migration checks, Debug builds and a six-page real-hardware smoke. That read-only baseline is superseded by the separately committed performance V2 scoped writer/restore backend; live adoption remains unverified. [Parameter audit](GAME_PERFORMANCE.md) · [Migration evidence](FUNCTION_MIGRATION.md).

The ten locale resources are zh-CN, en, ja, ko, ru, es, de, fr, pt-BR and zh-TW. Static coverage does not establish naturalness or every dynamic string. Signed-release availability, actual installation and recovery remain separate evidence: [Native updates](NATIVE_UPDATES.md).

## Documentation and resume

Maintain paired English and Simplified Chinese READMEs with relative language links and equivalent release information.

For materially changed public views, use real localized App windows, retain source, build, capture conditions and original image hashes in [image provenance](images/README.md) and the existing manifest. Reuse images when their content still represents the view. Do not require an old capture to match a new source fingerprint.

Review affected strings in all ten locales and the relevant README descriptions. Check changed images for language, accuracy, accessibility and sensitive data. Mark unavailable captures explicitly. Do not fabricate UI or substitute another language. Image checks can corroborate file integrity. Visual claims require inspection of the affected view.

`.codex/task-queue.json` and `.codex/*progress.md` are historical task evidence, not current rules or an automatically waking queue. Use the [development status](DEVELOPMENT_STATUS.md) as the entry point for current evidence.

中文要点：沿用固定功能分支和共享进度；CoreSnapshot 保持历史指针。凭据默认会话内存，可选按目标和角色绑定的本地 AES-GCM 保存，不使用 Keychain。取消后核对真实状态，不能把进程／主菜单／EAC／联机当作同一证据。性能操作保留安全门槛，实机效果仍需验收。中英文 README 同步维护，历史断点不会自动唤醒 Codex。

## Archive access retained from the earlier main README

The complete terminal launcher remains in [legacy-script](https://github.com/LSJOP/helldivers2-fx-launcher/blob/legacy-script/README.md), with a [script archive ZIP](https://github.com/LSJOP/helldivers2-fx-launcher/archive/refs/heads/legacy-script.zip). Existing local script installations are not changed. Old main ZIP/raw-main script URLs now refer to Native content; use legacy-script for the original script paths. The pre-migration [0205aca commit](https://github.com/LSJOP/helldivers2-fx-launcher/tree/0205acaec3b32024df180a6dfb8ecc587e2f1914) remains accessible. No old release or tag is deleted by this merge. The earlier main README's Phase 1 disabled-launch/five-page claims are superseded by the verified current source, not retained as current capabilities.

原终端脚本、ZIP 和历史提交入口保持有效；旧 main.zip／raw-main 路径现为 Native 内容，访问原脚本请改用 legacy-script。本次整合不修改既有脚本安装、不删除旧 Release 或 Tag。
