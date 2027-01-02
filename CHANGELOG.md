[简体中文](CHANGELOG.zh-CN.md) | English

# Changelog

All notable changes to the HELLDIVERS 2 FX Launcher are recorded here, newest first. Unreleased entries have no release date. From v1.8.0, [the release index](native-app/Resources/release-notes-v1.json) and localized summaries supply this changelog, What's New and GitHub Releases. Keep additional technical details below each summary.

v1.0.4 (2026111601) was published on 2026-11-16. Real cross-version in-app upgrade, automatic restart and production failure recovery have not been validated.

## Unreleased

## Beta releases

### v1.6.4-beta.17

<!-- highlights-en:start -->
- FX 1.14.0 or later is required. The launcher prompts you to upgrade older versions.
- Choose DX11 or DX12. The launcher manages compatibility tools and defaults to DX11 with DXMT.
- Game Performance now uses FX’s built-in MetalFX 2×. Frame generation is off by default.
<!-- highlights-en:end -->

To change frame generation during play, open Settings → Games → HELLDIVERS 2 in FX. Existing game settings take precedence. The launcher no longer ships a separate frame generator.

### v1.6.4-beta.16

<!-- highlights-en:start -->
- FX 1.14.0 handles MetalFX 2×. Turn it on in FX’s Display settings. It starts off by default.
- Game Performance shows the last recorded game and screen frame rates when FX reports them.
- Updated the DX11 compatibility tool selection for FX 1.14.0. Your previous MetalFX choice stays with FX 1.12.1.
<!-- highlights-en:end -->

In short solo bridge tests on an M4 Pro at 1080p and 120 Hz, both implementations displayed close to 120 FPS. Estimated original-frame presentation latency was lower with FX 1.14.0. Frame spacing was more even on the older stack. Input latency was not measured. Fast turns, occlusion edges and small scrolling text may still show artifacts.

### v1.6.1-beta.15

<!-- highlights-en:start -->
- In 1080p tests, experimental Quality mode used less GPU time to generate intermediate frames.
- During camera turns, high-contrast edges drifted less and moving areas were less likely to repeat the current frame.
- Fast turns and nearby objects can still cause blocky artifacts. Thin scrolling text may blur.
<!-- highlights-en:end -->

In two 1080p solo bridge comparisons, median GPU time to generate an intermediate frame fell by about 0.09 ms in experimental Quality mode. P95 rose in the second pair. Brief original-only bursts occurred. With generation off, 303 positive passthrough receipts included 6 repeated timestamps and 7 gaps in frame numbering. The continuity check failed. No improvement in original FPS, 1% low, input latency, memory use or stability has been established.

### v1.6.1-beta.14

<!-- highlights-en:start -->
- In 1080p tests, MetalFX used less GPU time per generated frame in both Performance and experimental Quality modes.
- Experimental Quality mode reduces drift along stationary edges during camera turns. Some artifacts may remain around moving characters.
- The launcher now starts the selected FX executable directly. It checks the disk identity first and stops if it cannot confirm the target.
<!-- highlights-en:end -->

### v1.6.1-beta.13

<!-- highlights-en:start -->
- MetalFX uses less GPU time to generate frames in experimental Quality mode.
- At 1080p, this mode skips one intermediate texture, saving about 8 MiB of texture memory in testing.
- Performance mode, in-game switching and automatic fallback to original frames are unchanged.
<!-- highlights-en:end -->

### v1.6.1-beta.12

<!-- highlights-en:start -->
- The launcher reuses process data during gameplay and skips redundant checks while a task is running.
- Network monitoring continues when the window is hidden. The dashboard shows the latest sample when you return.
- Logs update only the rows that change. Cancelling or retrying a download clears progress from the previous attempt.
<!-- highlights-en:end -->

### v1.6.1-beta.11

<!-- highlights-en:start -->
- Turn on MetalFX to select Proton-FX and DX11/DXMT automatically. Changes that need a restart wait for the next launch.
- The launcher checks the game’s existing Proton prefix and repairs missing WineMetal dependencies from the bundled package.
- Cold starts show setup progress and failures. The running indicator requires a presented generated frame. Quality mode remains experimental.
<!-- highlights-en:end -->

### v1.6.1-beta.10

<!-- highlights-en:start -->
- On FX 1.12.1, MetalFX improves frame pacing, recovery after late frames and the return to original frames when switched off.
- Choose Performance or experimental Quality in Game Performance. Fast turns and nearby objects can still show block artifacts.
- The launcher checks compatibility and prepares matching components for Proton-FX and DX11/DXMT. It reports worker status and defers unsafe changes to the next launch.
<!-- highlights-en:end -->

### v1.6.1-beta.8

<!-- highlights-en:start -->
- Bundles experimental MetalFX frame generation for 1080p on compatible FX 1.10.1, with FXFG v0.1.0-beta.1 and Compatible v0.3.3-beta.1. The switch defaults to off; no separate component download is needed.
- One 1080p ship-bridge test measured 60.50 displayed FPS over 120 seconds with MetalFX on, versus 48.54 in a shorter off sample. Original rendering slowed with MetalFX on. Stable 2× was not verified.
- Unsupported configurations fall back to original frames. This pre-release does not change the Stable update channel.
<!-- highlights-en:end -->

### v1.6.1-beta.7

<!-- highlights-en:start -->
- MetalFX 2× is now available as an experimental preference in Game Performance, off by default and saved only in Beta.
- Frame generation remains unavailable while compatible components await stability, image quality and safe fallback acceptance. Enabling the preference shows Waiting for compatible component.
- Unverified FPS values stay blank. Official FX records are still read after game exit; no in-game overlay or background service is added.
- The official FX runtime and Stable v1.6.1 remain unchanged.
<!-- highlights-en:end -->

### v1.6.1-beta.6

<!-- highlights-en:start -->
- Game Performance shows the last session’s average FPS at a glance, with a larger gauge and detailed metrics when expanded.
- Adjust border glow and Vortex particles in the Interface Theme card. Changes preview live, are saved automatically, and can be reset.
- FPS is still read from official FX records after the game exits. No in-game sampling was added.
<!-- highlights-en:end -->

Wings of Annihilation, captured in the approved Mac review build with fixture statistics: [Game Performance](docs/images/reviews/v1.6.1-beta.6/wings-game-performance.jpg) · [Theme controls](docs/images/reviews/v1.6.1-beta.6/wings-theme-controls.jpg). No new gameplay or FPS comparison was run.

### v1.6.1-beta.5

<!-- highlights-en:start -->
- Browse FX installations without scanning remembered removable volumes; reuse graphics choices only for the verified disk.
- Improve memory chart hover behavior and local FX diagnostics, including WMTR long frames and separate transition markers.
- Known issue: the bridge transition still stutters, and Thin JE + DX11 can become unresponsive. Beta.4 also reproduces this; gameplay acceptance is incomplete.
- This is a launcher-fix preview. No game FPS or transition speedup is proven; short CPU samples were taken under different conditions and do not establish a gain.
- Thin JE v1.0.0 and FX defaults are unchanged. Active macOS Swap reclaim remains unresolved.
<!-- highlights-en:end -->

The launcher preserves its controls after a failed session closes and keeps the current themes, animations and sound. FX still owns automatic memory reclaim; the launcher does not clear macOS Swap.

### v1.6.1-beta.4

<!-- highlights-en:start -->
- Reuse local FX game statistics without adding an in-game overlay.
- Reduce redundant host-memory samples while preserving pressure alerts.
<!-- highlights-en:end -->

### v1.6.1-beta.3

<!-- highlights-en:start -->
- Keep the selected Proton and graphics mode when launching.
- Verify the active FX installation and its actual game disk before changes.
- Extend the bridge artwork and add independent launch-button and sidebar motion.
- Keep diagnostic report copying while simplifying the Logs page.
<!-- highlights-en:end -->

The two border effects now move local compositing layers rather than redrawing each SwiftUI gradient on every frame. Vortex settings are unchanged. Manual memory reclaim is disabled while a game is starting, running, exiting, or its state is unverified.

### v1.6.1-beta.2

<!-- highlights-en:start -->
- Restore visible selected-card border motion and Vortex particles.
- Reduce the cost of decorative animations.
- Fill shared page headers with the bridge artwork.
- Make Proton and DirectX choices and status clearer.
- Show clean, localized software update highlights.
<!-- highlights-en:end -->

### v1.6.1-beta.1

- Independent Apple Silicon Beta; the Stable update channel is unchanged.

<!-- highlights-en:start -->
- Adds an immersive transparent title bar and matching bridge headers, while preserving the Dashboard battlefield artwork.
- Extends translucent tactical panels throughout the app and respects system accessibility settings.
- Adds independently switchable selected-card border flow and Vortex particles that pause outside a visible foreground window and during gameplay.
<!-- highlights-en:end -->

### v1.6.0-beta.10

- This independent Beta retains the tested artwork and V3 interface sounds.

<!-- highlights-en:start -->
- Annihilation has distinct flag battlefield and fleet city artwork, a softer header fade, and full 3:1 theme previews. Super Earth gameplay layout and artwork are unchanged.
- Eight original V3 mechanical interface sounds ship with the existing volume, enable, background and gameplay mute behavior.
- The Beta updater distinguishes genuine GitHub throttling from ordinary failures and resumes checking after cooldown. The Stable feed and trust chain are unchanged.
<!-- highlights-en:end -->

### v1.6.0-beta.9

- Adds immediately switchable Super Earth and Annihilation themes with remembered selection, a static tactical grid and a subtle watermark. Annihilation uses high-resolution scenes, red accents and an original silver command insignia. The existing Super Earth hero and overview layout stay unchanged.
- Adds eight original V2 interaction sounds, a persistent enable switch and volume control. The launcher keeps quiet during gameplay and does not change game audio or input/output devices.

### v1.6.0-beta.8

- Fixes an authorization error when cold-starting a previously configured Proton-JE DX11 environment. The launcher now starts FX before binding credentials to its live connection.
- Allows a single official credential refresh after a confirmed password rejection on the same verified FX image and account. It never retries the same rejected password.
- Follows a verified same-volume FX installation rename when restoring saved configuration history. A copy does not inherit the original image’s configured status.
- Avoids a redundant macOS memory pressure query and suppresses repeated UI updates when the displayed image path is unchanged.

<!-- highlights-en:start -->
- Distinguishes an SSH host identity warning from a connection, password or administrator authorization failure. Host key checks remain strict.
- Shows graphics switch progress and errors in the graphics card without duplicating them at the top of the Dashboard.
- Known limitation: FX can report that it previously applied a password even if the current Guest rejects it. Successful SSH/sudo authentication and two-way graphics switching have not been verified on the affected image.
<!-- highlights-en:end -->

### v1.6.0-beta.7

- Presents structured runtime logs with six outlined severity labels, source-level classifications and a simpler local timestamp. Complete exports retain the original timestamp precision.
- Reuses verified Proton-JE cache entries in the selected FX image when already available.
- FX startup binds the selected physical image and reuses saved credentials for that same image and account across endpoint changes. Normal launch no longer asks for a second confirmation.
- Configured images reuse the existing launch path and verified components. If an FX version change requires a DXMT layer transition, use Check Environment; the safety guard remains in place.
- The Beta updater coalesces requests, reuses fresh results and respects GitHub cooldown responses without changing either channel’s signing policy.
- Settings uses consistent primary and secondary controls, and FX management shows its progress and errors inline.

### v1.6.0-beta.6

- Uses the same independent production Beta signing key and unchanged runtime components for the next signed modular update.
- Check the exact renderer contract in the signed Proton-FX installer before fetching Proton-JE; preserve the previous tool when the FX layer does not match.

### v1.6.0-beta.5

- Establishes the independent production Beta update trust chain, modular updates and the signed full package fallback. Beta.4 needs one final DMG installation.
- Restores the approved RF FEX and Proton-JE payloads in the Beta, including the corresponding source on the release.
- Recovers verified legacy DXMT ownership before changing the active graphics layer; ignores unproven clone state.
- Shows local time in structured log rows while preserving exact UTC in the full export.

### v1.6.0-beta.4

- Tie FX status and configured dispatch to the actual image and its write generation; keep outdated or incomplete setups distinct from configured ones.
- Add verified idle-Guest FX Stop and Restart, structured selectable logs, and retain safe FX-native resource ownership.
- Prepare an independent signed Beta installer path; the public build remains manual-install while the independent signer is unavailable.

### v1.6.0-beta.3

- Local M4 Pro development build reached the ship bridge with FX 1.10.1 and Proton-JE/DXMT on an isolated image. Clean in-game exit, post-exit memory return and multiplayer are not verified.
- Leave FX CPU, RAM and GPU budget settings in the user’s control, including graphics restarts and old receipts.
- Adapt the managed Proton-JE DX11 route to FX’s standalone DXMT layout without patching stock Proton, and handle FX versions where Steam owns graphics preparation.
- Move FX discovery and maintenance actions below the instance list and display actual launch progress in place.
- Show the multiplayer indicator as ready when IPv4 and UDP pass and no explicit failure is observed.

### v1.6.0-beta.2

- Distinguishes an already-running FX from pending or disabled SSH; reuses the selected instance and awaits fresh Steam sign-in evidence before launching the game.
- Detects FX’s standalone DXMT layout before attempting the legacy Proton-JE DX11 setup; leaves existing tools unchanged.
- Shows newest logs first, with native text selection and copy; exports remain chronological.
- Puts the failed operation and reason first in diagnostic reports, with key lines from that task.
- Restores automatic and manual Beta release checks, with a verified GitHub DMG link while in-app installation remains disabled.
- Uses consistent FX wording and opens the other release channel only when requested.

### v1.6.0-beta.1

- First separately installed Beta build, with FX instance recall and distinct update targets.

## Releases

### v1.9.0 — 2027-01-02

<!-- highlights-en:start -->
- The new Network card separates HELLDIVERS 2 services, Steam and UDP. Open diagnostics for regional tests.
- Select Install on a supported mod to reuse a verified download or queue the installation. In Local Import, you can retry or show the file in Finder.
- Mark a disconnect during play and review events from your last eight sessions.
- Featured and FX Official now show the FX Performance HUD card. Managed installation is not yet available.
- View IPv6 on your Mac’s physical network adapters. You can turn it off and restore the previous settings after confirmation.
<!-- highlights-en:end -->

Network checks pause during play. Detailed diagnostics show network type, NAT and P2P indicators. FX Network Center can supply a local comparison file. No NAS is required. Service measurements cannot establish a player’s latency or the cause of a disconnect. FX keeps its standard network backend.

Install requests survive a restart and wait for the selected FX environment to be ready and the game to exit. You can cancel them or retry from the download cache. FX Performance HUD 1.3.0 remains a separate manual download.

### v1.8.2 — 2027-01-02

<!-- highlights-en:start -->
- FX Official identifies mods developed and maintained by the FX Launcher team. These mods have their own releases.
- Automatic mod updates are off by default. If you opt in, compatible updates wait until you exit the game.
- Session Clock, Supply HUD, HUD Kit and Reminder are third-party mods. Existing installations and verification history are preserved.
<!-- highlights-en:end -->

### v1.8.1 — 2027-01-01

<!-- highlights-en:start -->
- Filter mods by function. Each of the 12 categories has its own cover color and artwork in both themes.
- Expand a card to see the full preview, dependencies and verification history. The other column stays in place.
- Mod photos fill more of the cover. Eligible GameBanana previews stay available offline. Unconfirmed versions stay hidden.
- Browse 12, 24 or 48 mods per page and search by equipment. Supported downloads and local imports show replacement targets and potential conflicts.
- Share a mod profile without sharing the files. Check updates, revisit recently viewed mods and clear old backups while keeping a rollback copy.
<!-- highlights-en:end -->

**Downloading and installing.** Eligible public GameBanana files and verified GitHub Releases assets can be downloaded in the launcher. For Nexus Mods, restricted files or multiple download choices, open the author's page and use Local Import. Matching uses local checksums and catalog information. Your files stay on your Mac.

**Before applying a profile**, review missing mods, dependencies and conflicts. Two patches in the same archive can affect different resources. Unknown targets stay unconfirmed. See the [MOD guide](docs/reports/v1.7.0-mod-manager.md#mod-library-v181) for details. Real mod packages were checked in isolation. In-game compatibility varies by game build.

Third-party mods may cause game crashes or account bans. Only install files from trusted sources.

### v1.8.0 — 2027-01-01

<!-- highlights-en:start -->
- Find featured, popular and recently updated mods. Filter by source and sort by download count.
- Import several mods at once and review conflicts before installing. With FX off, you can still see your last synced list.
- Change the theme, visual effects and sounds together in Interface Settings.
- A short first-run tour shows you where to start. After an update, see what changed even when offline.
- Check Environment explains issues and lets you review repairs before changing files or settings.
<!-- highlights-en:end -->

After one successful sync, you can inspect the saved list while FX is off. Changes to game files require a live connection with the game closed. On the Local Import tab, review archives, loose patches and their companion files together, select variants and retry failed items. Shared components are reused. Patch priority is independent of list sorting.

The catalog refreshes every 12 hours outside gameplay. Download history, favorites and verification records stay on your Mac. See the [MOD guide and compatibility limits](docs/reports/v1.7.0-mod-manager.md#mod-library-v180) for file recovery, profiles, image caching and the difference between a platform download and a verified install.

Third-party mods may cause game crashes or account bans. Only install files from trusted sources.

### v1.7.0 — 2026-12-31

<!-- highlights-en:start -->
- Browse featured mods and open HELLDIVERS 2 community sites in your browser.
- Drop archives, folders or patch files into Mod Manager to review and install them.
- Reuse shared components, repair missing files and disable all managed mods in one step.
<!-- highlights-en:end -->

FX Session Clock and FX Supply HUD share the built-in FX HUD Kit. Get HD2 Ping Overlay from its author. MDL3 and HD2 Data Hub are verified on demand or imported from the original ZIP. After setting up MDL3, quit and relaunch the game once.

All mods are optional. Review conflicts before applying changes. Unmanaged files stay read-only without explicit adoption. Check installed mods again after a game update. Third-party mods may cause crashes or account bans. Multiplayer and in-mission HUD accuracy were not retested for this release.

### v1.6.6 — 2026-12-31

<!-- highlights-en:start -->
- Choose Performance, Balanced or Quality in Graphics Mode, or customize the resolution and render scale.
- Control DXMT upscaling and FX MetalFX 2× separately. Existing settings are preserved until you make a change.
- Preview three sound themes in Settings. Your volume and mute preferences are preserved.
<!-- highlights-en:end -->

The launcher keeps its product name after an update. Upgrading from v1.6.5 requires one full download. Your settings stay in place.

Game Performance shows the last verified FX snapshot. Missing measurements stay unknown.

DX11 presets use Native 100%. Performance and Balanced request 1080p and 1440p with 2× respectively. Quality requests 2160p without generation. Available modes depend on the display and Guest. DXMT upscaling cannot be combined with 2× here. DX12 keeps its existing launch path.

### v1.6.5 — 2026-12-30

<!-- highlights-en:start -->
- FX 1.14.0 or later is required. The launcher prompts you to upgrade older versions.
- Choose DX11 or DX12. The launcher manages compatibility tools and defaults to DX11 with DXMT.
- Game Performance now uses FX’s built-in MetalFX 2×. Frame generation is off by default.
<!-- highlights-en:end -->

The launcher now uses Proton-FX Compatible for DX11 and the stock Proton-JE tool for DX12. It carries forward your graphics choice and preserves your existing game data. Change frame generation in Game Performance before starting FX or in the official FX settings while playing. This release also retains microphone access and disk identity checks.

### v1.6.4 — 2026-12-30

<!-- highlights-en:start -->
- Fixed a missing macOS permission prompt that could leave the microphone silent in HELLDIVERS 2.
- To use voice chat, allow microphone access when macOS asks on behalf of the launcher.
- We verified microphone input in the game. We have not verified whether other players can hear you.
<!-- highlights-en:end -->

- If you previously denied access, open System Settings → Privacy & Security → Microphone and enable HELLDIVERS 2 FX Launcher. The patch leaves your audio devices and mute settings unchanged.
- With FX 1.12.1, the Steam voice test and in-game microphone input responded to a physical microphone. Game audio and microphone input worked with MetalFX 2× Performance both on and off. Frame generation remains off by default and keeps your saved choice.
- To roll back, exit the game and quit FX and the launcher. Replace the Stable app with the [v1.6.3 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3). Keep your application data and game files. The microphone issue may return on v1.6.3.

### v1.6.3 — 2026-12-29

<!-- highlights-en:start -->
- Stable now includes MetalFX 2× frame generation in Performance mode. It is off by default.
- Open Dashboard → Frame rate record to turn it on. The launcher remembers your choice.
- During a supported game session, you can turn generation off to show only original frames, then turn it back on.
- Fast camera movement can still cause artifacts or blur. Experimental Quality mode remains in Beta.
<!-- highlights-en:end -->

- The verified setup uses FX 1.12.1, a Mac with MetalFX frame interpolation support on macOS 26 or later, DX11/DXMT and a 1920 × 1080 game surface. Switch on before launching to prepare the matching Compatible tool. The launcher may restart FX. If you see “On next launch”, relaunch the game when ready.
- Stable bundles FXFG 0.1.0-beta.5 and Proton-FX Compatible 0.3.3-beta.2 from [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15). The Stable update signature and file checks cover the pair. Enabling it can switch the selected tool to Compatible. Turning it off stops generation and keeps the selected tool.
- Some frames may pass through unchanged. After disabling generation, earlier tests recorded repeated presentation timestamps and gaps in frame IDs. These receipts alone cannot establish dropped frames. Investigation continues in Beta.16. No improvement in original FPS, input latency or memory use has been established.
- To roll back, disable generation, exit the game, restore your previous tool if needed and quit the launcher. Install the [v1.6.2 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2) over the Stable app. Keep your application data and game files.

### v1.6.2 — 2026-12-29

<!-- highlights-en:start -->
- The launcher now checks the selected disk before starting FX or restarting it for a graphics change. It stops if it cannot verify the disk.
- Logs refresh only changed lines. Long diagnostic reports keep the final event and still hide sensitive data.
- After you cancel or retry an update, progress from the previous download no longer appears.
- Frame generation stays off in Stable. Experimental MetalFX frame generation is available only in Beta.
<!-- highlights-en:end -->

- The launcher reuses FX process information within each check and defers redraws while its window is covered. Network sampling continues on the existing schedule.
- Your settings, disk selection, game saves and existing Proton tools stay in place. Stable keeps its own signed updates. It does not include the experimental FXFG package.
- Bridge transitions can still pause. Earlier sessions sometimes stopped responding. This release makes no claims about game FPS, input latency or memory use.

If the updater runs with a custom `umask 077`, macOS can extract six symbolic links with different permissions. The integrity check then stops the update before replacing the app. This also affected v1.6.1. Use the [verified DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.2/HELLDIVERS2-FX-Launcher-v1.6.2-arm64.dmg) in this case.

### v1.6.1 — 2026-12-11

<!-- highlights-en:start -->
- Launch or repair supported FX environments from the Dashboard. Compatible FX versions use Thin Proton-JE with DX11 by default.
- Use the four-page interface with Wings of Annihilation by default, independent Dashboard details and system language matching.
- Read the last verified FX frame rate record after game exit. The bridge transition can still pause.
<!-- highlights-en:end -->

- Keeps saved FX, image and graphics choices. Older FX can continue with the managed Legacy JE route, and stock JE/DX12 remains available.
- Cold and warm Thin JE/DX11 runs on FX 1.10.1 completed bridge interaction and normal exit. Earlier runs sometimes became unresponsive. These runs do not establish a performance improvement.
- FX still owns automatic memory reclaim. The launcher does not actively reclaim macOS Swap.

### v1.5.2 — 2026-12-10

<!-- highlights-en:start -->
- English sidebar artwork follows the selected language.
- Network locations use localized names and geographic ordering.
- The probe menu lists enabled regions, global fallback and custom nodes.
<!-- highlights-en:end -->

- Mainland China and Hong Kong endpoints remain in the internal catalog pending confirmation of service policy.

### v1.5.1 — 2026-12-05

<!-- highlights-en:start -->
- Adds nine verified regional STUN targets and a second global bootstrap.
- Offers manual region selection and a custom STUN endpoint.
- Applies each node’s minimum probe interval.
<!-- highlights-en:end -->

- Cloudflare and Twilio supply the global bootstrap pair. The fixed locations are Tokyo, Singapore, Mumbai, Frankfurt, Dublin, Ashburn, Umatilla, Sydney and São Paulo. Mainland China and Hong Kong remain candidate-only.

### v1.5.0 — 2026-12-05

<!-- highlights-en:start -->
- Waits for SteamOS sign-in and resumes the requested operation.
- Shows the active switch stage and measured download progress.
- Removes public IPv6 and HTTP exit checks.
<!-- highlights-en:end -->

- The catalog includes one global Cloudflare bootstrap node. Fixed regional coverage is unavailable. Network indicators describe the measured Mac or SteamOS path.

### v1.4.2 — 2026-12-05

<!-- highlights-en:start -->
- Gameplay and maintenance share one runtime state.
- The launcher reuses SSH connections and checks only changed Proton-FX files.
- Startup prioritizes the selected FX and checks the app signature in the background.
<!-- highlights-en:end -->

- Multiplayer stability and normal game exit remain partially verified. This release includes no new live gameplay measurements.

### v1.4.1 — 2026-12-05

<!-- highlights-en:start -->
- Proton and graphics modes switch directly from the graphics card.
- Game sessions pause environment checks and component maintenance.
- New installers use the official name and offer a compatible update for older installations.
<!-- highlights-en:end -->

- Proton and graphics mode changes run directly, with progress and errors inside the graphics card.
- Switching back from Proton-FX restores the previous Steam compatibility mapping.
- The sidebar uses the supplied artwork and stays in place as the Dashboard changes.
- The DMG uses the official app and executable names. The update ZIP retains the legacy entry point and migrates the old app name after installation.
- Environment checks, component maintenance and optional Guest probes pause during gameplay for both Proton modes. Multiplayer stability and normal exit remain partially verified. Quick match and exit stalled in the isolated test environment.

### v1.4.0 — 2026-12-04

<!-- highlights-en:start -->
- The compact graphics card brings FX controls into view sooner.
- Settings links to the Proton-FX project.
- New installers use the HELLDIVERS 2 FX Launcher name.
<!-- highlights-en:end -->

- Choose Proton-FX Compatible alongside the default Proton-JE. Proton-FX uses DirectX 11 (DXMT) and receives signed updates independently of the launcher.
- See the version installed in the selected FX instance and whether an update is available.
- Start from the full-width launch button. The DX11 indicator turns green after the launcher detects the active renderer.

### v1.3.1 — 2026-12-03

<!-- highlights-en:start -->
- Network checks follow the Mac’s current HTTPS and UDP routes independently.
- The launcher reuses the recommended DX11 tool and preserves your Steam tool selection.
- Open Memory, DX11, and Network from the Dashboard with smoother transitions.
- Read version highlights offline and open the project and full release notes from Settings.
<!-- highlights-en:end -->

### v1.3.0 — 2026-12-03

- Open Memory or Network from the Dashboard. The sidebar has five pages, and FX selection and controls are on the Dashboard.
- See memory pressure and sustained compression and swap activity. Keep manual and automatic reclamation of eligible launcher memory.
- Follow probe latency, jitter and packet loss, review up to 60 minutes of samples, and see Mac and SteamOS network paths separately.
- Refresh network probes and manage SteamOS IPv6 from the Dashboard. Connection credentials remain in Settings.
- Show launch progress during launch and preserve failure details and retry.
- System swap reclamation and the experimental Wine module remain under investigation.

### v1.2.8 — 2026-12-02

- Keep one launch button and one progress display. Start or reuse the selected FX instance and resolve SteamOS credentials against its live connection. Detect the game process and its exit automatically.
- Show physical, used, compressed and swap memory on the Dashboard. Report macOS memory pressure separately from recent swap activity.
- Offer manual and default-on game-exit reclamation of idle launcher resources, with measured host readings before and after.

### v1.2.6 — 2026-12-02

- Reuse the selected running FX and SteamOS instance and discover its SSH forward. Manage SSH and sudo in Connection Settings.
- Verify existing DX11 configuration and avoid restarts and configuration writes for stale receipts alone.
- Check the DX11 prefix for links into other Wine tools and retain the original links and stable rollback path.

### v1.2.5 — 2026-12-02

- Automatically recover the approved Proton-JE tool when signed-package files drift and its directory also contains ordinary Python caches. Preserve the original tool for rollback.
- Refresh Proton verification on one-click launch and include the conflicting file and repair outcome in diagnostics.
- Wait for Steam to finish installing prerequisites when launching a fresh DX11 prefix.

### v1.2.4 — 2026-12-01

- Reduce CPU use during FX identity and resource verification with streaming CryptoKit SHA-256, preserving hashes, read limits, and trust checks.

### v1.2.3 — 2026-12-01

- Add a dedicated DX11 card between FX and Network. Remove the separate graphics mode row from the launcher overview.
- Bind the active state to the current Guest boot and game process. Reuse the existing game-lifecycle request without a separate polling loop or background process.
- Keep the approved Proton-JE release. The Wine thread-stack repair remains experimental.

### v1.2.2 — 2026-11-30

- Restore saved DX11 + DXMT after an FX restart. The launcher verifies the selected FX, disk, Guest, Steam settings, and DXMT files before dispatching the game.
- Repair overwritten DXMT files in the game's dedicated prefix. Report confirmed rendering only when the running game's modules, D3D11 device initialization, and WMTR connection agree.
- Preserve the current audio configuration during DX11 setup and repair. Reap native helpers when operations are interrupted or exceed output limits.
- Keep the approved Proton-JE tool. The ongoing Wine thread-stack issue and experimental compatibility tools are tracked in the [test report](docs/environment/HD2_DX11_PERSISTENCE_AND_MEMORY_20261130.md).

### v1.2.1 — 2026-11-30

- Default to DX11 + DXMT while preserving saved graphics choices and the DX12 fallback.
- Check DX11 Compatibility Revision 1 at setup and launch, migrate historical settings, and recover the supported VirtIO duplex profile. Preserve personal game settings.
- Require public IPv4 egress and a credible socket path. Verify IPv4 UDP with STUN and use SteamOS evidence when FX is running. Network status remains advisory.
- Show the estimated bytes for the selected update resources and refresh download progress when using the verified full ZIP fallback.

### v1.2.0 — 2026-11-30

- Allow publisher-signed FX releases to attempt experimental DX11 when the bundled DXMT host library and Guest layer are present. Remove fixed version and library-fingerprint requirements.
- Stop forcing playback-only audio in DX11. Restore settings owned by earlier launcher transactions when they still match. Physical microphone and restart results depend on live verification.
- Check host IPv4 over authenticated TLS and UDP over transaction-verified IPv4 STUN, following the active proxy or tunnel policy. Dashboard lights refresh every five seconds and reflect the current FX, network and multiplayer evidence.
- Check Stable updates automatically at a selectable interval. Reminders can be deferred for six hours or skipped per version. Downloads and installation are initiated by the user.
- Remove technical presentation from ordinary pages, keep operational controls and preserve the existing artwork, themes and ten languages.

### v1.1.3 — 2026-11-30

- Dashboard shows FX, Network and Multiplayer. Independent Mac IPv4 and UDP indicators refresh every 15 seconds, including in the background. Hover for the last result, UDP latency and recent success rate.
- The multiplayer indicator describes basic Mac connectivity. Guest NAT and actual multiplayer have independent evidence, and network indicators never block game launch.
- Steam, EAC and the explicit SteamOS network diagnostics remain available. Full NAT behavior requires a compatible discovery server. The current app reports unverified mapping and filtering.

### v1.1.2 — 2026-11-29

- Select FX to connect automatically. Use applied credentials from the official FX interface when available. Keep Settings-based manual password entry and encrypted storage, scoped to the SteamOS image.
- Reduce duplicate SSH and sudo authentication, and try this image’s saved manual password when the automatic credential cannot be used.
- Simplify First-Run Setup and Environment, put common Settings first, and show the full right-hand artwork in the first window. Narrow windows resize the artwork, and the launcher remembers window size.
- Compatibility depends on the FX interface and selected image. FX 1.9.15 is the tested DXMT configuration. Full clean SteamOS installation, production update failure recovery and multiplayer were outside this test scope.

### v1.1.1 — 2026-11-29

- Enter the SteamOS password once in Settings and recover from authentication failures in place. SSH and sudo authenticate independently. Saved credentials are encrypted and scoped to the FX instance, disk and connection endpoint.
- Reuse healthy SSH connections and setup inspection results while the FX and Guest identity still match. Recheck after deployment or on request.
- Check DX11 compatibility after Steam reports ready. Carry the latest game settings between prefixes and restore the original DX12 launch options, TAA and audio settings when switching back.
- Copy a redacted diagnostic report with component, authentication, renderer and audio details.
- Earlier candidates reached the ship bridge in DX11 and DX12 on FX 1.9.15. DX12 remains the default and DX11 audio uses the playback-only profile. Physical microphone input and two-way voice chat remain unverified.
- Fresh installation, in-app upgrade and restart, and update failure recovery were waived for this release and remain unverified.

### v1.1.0 — 2026-11-28

#### v1.1.0 — DirectX 11 Performance Mode

- Add experimental DirectX 11 through FX’s built-in DXMT and Metal. DX12 remains the default. Enable DX11 in Game Performance, then launch from Dashboard.
- Configure a separate Proton-JE tool and Wine prefix, select DXMT for HELLDIVERS 2, and verify that the running game loaded it. Keep game audio through the playback-only profile.
- Switch graphics modes on the same disk while reusing the installed game and Steam Runtime. Restore the original DX12 settings after the game exits. Recovery preserves a running game and can be retried.
- Reuse approved compatibility assets, improve first-time configuration and retry an isolated setup SSH forwarding collision once on the verified target.
- DX11 was tested on FX 1.9.15. DX11 on FX 1.9.12, multiplayer and full combat scenarios remain unverified. The experiment disables TAA and microphone input, requires consent for DXMT’s extended Guest access, and may show a game driver prompt that needs manual confirmation.

### v1.0.8 — 2026-11-27

- Queue a missing Steam Linux Runtime 4.0 through the authenticated Steam client. Wait for Steam to finish before deploying the bundled compatibility tools.
- Preserve the Steam library path when passing Runtime 4 to the RF FEX verification probe.

### v1.0.7 — 2026-11-27

- Dashboard launch and First-Run Setup use the same automatic setup path. Debug and Release verify and use bundled RF FEX and Proton-JE without developer-only flags, local approval files or an extra deployment prompt. The updater's signed RF module provides the fallback; Proton-JE keeps its pinned upstream fallback.
- Steam installs or validates Runtime 4 (4183110). The original ARM64 Runtime (4185400), stock FEX and Steam game files remain managed by Steam and FX. The RF registration keeps the audited provider configuration.
- Downloads include the arm64 App, DMG, full ZIP and signed App Core, RF FEX and Proton-JE update packages. The signed full ZIP supports older clients. Source and notices for the bundled compatibility tools accompany the release.
- The published v1.0.4 upgraded in-app to v1.0.7 with the signed full ZIP and a confirmed restart. The v1.0.5 and v1.0.6 ZIPs reproduced a Sparkle library-validation startup failure on the test Mac. Use the v1.0.7 DMG when an older App cannot open. Fresh FX 1.9.9 setup and HELLDIVERS 2 gameplay remain pending.

### v1.0.6 — 2026-11-26

- Environment setup checks the active Steam library for Steam Linux Runtime 4.0. If missing, setup asks Steam inside FX to install AppID 4183110 and checks readiness before continuing. Existing ARM64 Runtime remains under Steam management.
- App packages and incremental updates exclude the Steam-managed Runtime archive. The signed Schema 2 ZIP and Schema 3 manifest preserve compatibility with the existing update engine. The public packages exclude the controlled FX and Proton-JE payloads pending redistribution approval.
- In isolated testing, a target assembled from the Core ZIP and reused FX and Proton-JE resources passed the complete inventory and strict code-signature checks. The v1.0.4 updater code accepted the legacy signed manifest and full ZIP in a local test.
- Live Steam download and installation, fresh Guest setup, interactive upgrade and restart, and gameplay remain unverified for this release.

### v1.0.5 — 2026-11-25

- Introduce the component-level update engine with one-click download and installation. Compatible targets reuse verified matching components, assemble the complete App in isolation, and verify Ed25519 manifest signatures, SHA-256, and the assembled code signature.
- Retain verified full-package fallback, atomic replacement, automatic restart, and recovery when startup fails. The new protocol permits full ZIPs up to 2 GiB. This transition release provides a compact legacy-compatible ZIP and keeps existing settings, credentials and SteamOS installations.
- Include Dashboard V003 and restore the launch button after setup. Fix Steam sign-in detection when its connection log contains binary bytes or lacks a usable login record.
- Controlled localhost acceptance measured a 25.50 MB Core download against a 574.08 MB full ZIP, saving 95.56%, with approximately 9 seconds from the first ZIP request to startup confirmation. The three unchanged components had zero download requests in that test.
- Public packages exclude the three historical runtime payloads pending redistribution review. Guest detection timeout, fresh deployment, offline operation, two-reboot persistence and gameplay remain open.

### v1.0.4 — 2026-11-16

- Preserve the reviewed FX 1.9.12 environment evidence and comparison as historical documentation; this does not validate a new deployment.
- Real cross-version in-app upgrade, automatic restart after upgrade, and production failure recovery have not been validated.

### v1.0.3 — 2026-11-15

- Simplify software updates to a single download-and-install action with progress, retry and clearer errors.
- Refresh setup and launch workflow layouts, and place SSH credentials on the first-run page.
- Fresh-VM FEX deployment, live 1.0.2 → 1.0.3 update, game, EAC and multiplayer acceptance remain unverified. v1.0.1 users may need the DMG to upgrade.

## Historical development notes

- Report update archive safety errors and installation permissions with specific messages and diagnostic details.

- Redesign the setup and launch-preparation scenes as tactical workflow layouts; move First-Run Setup to sidebar position 01 and synchronize Command shortcuts. Dashboard remains the default.

- Simplify software updates to one download and install action with live progress and retry.

- Added an isolated, signed GitHub pre-release update channel for acceptance testing. Appearance preferences now persist across App restarts.

- On next startup, the update helper resumes cleanup or rolls back an interrupted atomic swap after validating the saved bundle identities. Production rollout is pending end-to-end acceptance.

- The update candidate hands the verified ZIP to a separate installer instead of starting a second download. The installer waits for the launcher to quit, atomically swaps bundles, and requires a per-run startup receipt. An unconfirmed launch triggers a swap back and a fresh launch of the old version.

- Historical v1.0.1 development candidate pinned the stable Ed25519 public key and adds an operator-only file signer with no Keychain access. The update service remains disabled pending single-download installation and rollback acceptance; v1.0.1 had not yet been published at that stage.

- Update candidate: connect the install action to verified download and expose cancellation during the native operation. Sparkle may still show its own confirmation and download again; installation and rollback are not yet accepted. v1.0.0 requires a trusted manual bootstrap because it contains no update key.

- Stream bounded, redacted workflow and launch events with per-attempt IDs, component progress and elapsed times; display local timestamps while exporting original ISO 8601 timestamps. Bound Steam/game waiting and stop showing 83% after failure. Live full launch and end-to-end EAC/gameplay validation remain pending.

- Align the displayed app name with system language: Simplified and Traditional Chinese use their respective names, and other languages use HELLDIVERS 2 FX Launcher. The internal project and data identities remain unchanged.

- Retain the five Dashboard cards with evidence-bound green/yellow/red/gray indicators and completed-step progress, with details folded by default. Verify the isolated status matrix and refresh reviewed English/Chinese Debug screenshots. EAC/multiplayer success remains unverified; no Release or DMG replacement.

The development entries below retain historical stage evidence; statements about candidate status describe that earlier stage, not the current v1.0.1 release.

- Simplify Dashboard to the brand banner, environment summary and one launch area with real completed-step progress. Restore reviewed historical RF components only in the authorized FX 1.9.9 test Guest; GUI launch and user-confirmed menu/ship pass, single-player/multiplayer and full updating remain untested.

- Check the SteamOS FX runtime graphics provider and x86-64 loader during environment preflight. The effective RootFS inside the game runtime remains pending verification.

- Show dashboard refresh times in Shanghai time even when the snapshot timestamp has no fractional seconds.

- Revalidate cached update SHA-256, Ed25519 and archive paths at installation; reject post-download changes and symlinks.

- Consolidate native launch/recovery and localized branding; retain configured stable update feed. Screenshot and live acceptance remain pending.

- Require SHA-256, an independent archive Ed25519 signature and ZIP metadata/path preflight before installation. Bind Sparkle installation to the verified archive signature, URL and version. Real upgrade/recovery acceptance remains pending.

- Keep acceptance DMG packaging exclusively ad hoc and remove certificate discovery and notarization calls. Reset prior FX runtime and game evidence when retrying the unified workflow.

- Accept structurally valid ad hoc launcher signing for the configured authenticated updater and allow the official stable GitHub Release appcast. Full installation and recovery acceptance remain pending.

- Allocate a process-local loopback Steam API tunnel for the default forwarding port, avoiding conflicts with another running App copy. Explicit custom ports and endpoint ownership checks remain active.

- Integration candidate separates installed FX runtime compatibility from provenance, with installation/fingerprint-bound confirmation and a bounded execution probe. Live acceptance remains pending.

- Add a shared Home/setup preparation state machine, completed-step progress, folded maintenance controls and guarded continuation into game launch. Scope deployment revisions to managed values, reconcile exact externally restored receipts and separate approved installed FX runtime readiness from candidate review. Live acceptance remains incomplete.

- Establish repository-owned development status and handoff, distinguishing main implementation, branch candidates and live acceptance.

- Require screenshot App/build identity, source commit and capture timestamp in addition to language paths and reviewed hashes.

- Start the existing guarded launch flow directly from the dashboard; ask for a credential only on an authentication error, then continue. Live FX launch remains blocked by the proxy mismatch.

- Add an experimental App-only FX runtime candidate build, review, guarded deployment and recovery route. A real Guest build succeeded, but executable hash review blocked deployment; real installation, recovery and gameplay acceptance remain pending.

- Restore identity-verified reboot completion across setup requests to prevent continuation plan mismatches; live regression remains pending.

- Ensure bundled network launch resources are executable and reject non-executable resources before starting FX.

- Fix the actual Steam API mismatch without clearing independent launch-option reads; show technical failures and distinguish a verified Proton package from an unverified or conflicting installation.
- Verify the upstream SHA-512 checksum in addition to SHA-256 and the full inventory. After configuration confirmation, gracefully reboot the FX VM once, reconnect and authenticate SSH, verify the expected machine/boot transition, then apply Steam settings. Live reboot/write acceptance remains pending.

- Restore process-memory-only SSH/sudo credentials for the verified-environment candidate. Remove the encrypted credential files and restart restoration added by the superseded candidate; target/session changes clear both roles.

- Use 127.0.0.1:2222 and user steamos without manual entry; blank SSH fields preserve current values and only populated changed fields are saved.

- Install the exact missing Proton-JE target from a pinned upstream archive with full inventory verification while Steam remains running; configure HELLDIVERS 2 launch options through Steam’s live API and select the verified compatibility tool after Steam discovers it. Detection stays read-only; configuration confirmation, game guards and receipt recovery remain required. Live SteamOS acceptance is pending.

- Replace the global first-run Steam shutdown requirement with per-operation deferral of Steam-managed file writes, manual SteamOS Properties guidance, and an explicit no-automatic-changes explanation. Game, artifact and offline write guards remain. Live SteamOS validation and refreshed screenshots are pending.

- Separate detected components from deployment permissions; show unknown evidence neutrally, keep IPv6 advisory and non-blocking, and discover Proton-JE across bounded tool directories without executing candidates.

- Passed component detections remain green independently of unrelated deployment restrictions.

- Remove FX/SteamOS version allowlists from first-run setup and FX performance editing; retain actual capability, architecture, identity, artifact, backup and write-safety checks. Version changes during an approved transaction still invalidate that transaction.

- Superseded candidate history: an earlier build remembered verified SSH/sudo passwords in installation-local encrypted files. The current verified-environment candidate removes that behavior and does not migrate or read those files.

- First-Run Setup now uses the same local FX copy eligibility as launch; intact local test copies no longer fail the entry check solely because they lack an official publisher signature. Guest authentication and deployment profile/artifact checks remain separate.

- Show local FX test copies using the custom test identity and allow their intact locally signed bundles to launch through normal confirmation. Preserve target/process/SSH binding and distinguish local copies from publisher-verified builds.

- Remove the duplicate First-Run Setup shortcut above the Dashboard hero; keep setup accessible from the sidebar.

- Automatically close the game launch sheet when the current launch completes with a detected game process. Keep failed, cancelled and unverified launches open for inspection.

- Add host, port and user fields under Settings → SSH connection settings, with guarded saves and session credential invalidation. Candidate only; actual Chinese/English settings captures checked, live connection validation pending.
- Fix duplicate selected FX entries in automatic discovery; correct current seven-page documentation. Real Guest/game and distribution acceptance remain pending.

- Isolated First-Run Setup development build: actual environment detection, versioned profiles, reviewable plans, durable receipts, offline Steam VDF transactions and drift-guarded recovery, with ten-language UI. Credentials are process-memory only; compatibility checking no longer changes IPv4 configuration. FX runtime/Proton distribution is blocked pending reviewed artifacts; fresh VM/game/EAC/multiplayer remain untested. Latest is unchanged.

- SteamOS network candidate: runtime IPv6 moved to Environment with explicit preview, confirmation, independent sudo authentication, full-interface backup and recovery. Game startup no longer writes or requires IPv6.
- Added bounded read-only VM, verified Steam TLS, Guest PlayFab and STUN/UDP diagnostics, ten-language UI and Python parity audit. Real Guest writes/gameplay remain unverified; no Latest publication.

### Memory-only candidate (not released)

- Replace credential-vault access and remember/delete/authorize controls with independent SSH/sudo session credentials and explicit provided/verified/failed states. Existing saved items are never read, migrated or deleted.
- Consolidate the UI simplification branch while retaining the 1188d59 sudo quoting repair. Each approved privileged SSH call now authenticates independently without cross-session timestamp assumptions, with password-free argv/env and detached command stdin.
- Bind credentials to canonical FX/executable/config/process evidence and verified Guest boot; clear on identity change/loss or exit.
- Require exact-change approval and backup/recovery receipts for Guest IPv6 changes; manual restore re-verifies boot, identity and current values. Historical Steam login alone no longer establishes Steam readiness.
- Candidate only: live authentication/configuration/game acceptance remains unverified; no Latest update or main merge.

- Fix remote sudo empty-prompt shell quoting and distinguish missing credentials, rejected authentication, policy denial, transport and command failures. Live passworded sudo acceptance and a replacement App release remain pending.
- Remove the shared FX status bar from all six pages without a replacement or placeholder. Preserve the sidebar, page styling, FX detection/management and launch services; content fills the available top area.

- Read-only SSH diagnostics also recognize the selected FX publisher-sealed stock gvproxy after signature, stable-content and process-ancestry verification. Game launch continues to require the pinned bundled networking backend.

### Added

- Settings → About includes App/build/Core versions, full source commit, build timestamp and actual running path, with copy support. Environment includes read-only SSH diagnostics with effective endpoint, authentication and Guest identity stages.

### Fixed

- Correct duplicate OpenSSH executable in argv, establish the controlling terminal required for GUI password prompts, pass secure credentials to SSH diagnostics, and distinguish connection refusal, timeout, authentication, host-key and protocol failures. Preserve FX identity checks and host-key verification. Live Guest acceptance remains pending.

### Fixed

- FX instance identity false positive: trim the `ps` command-column padding and normalize the one-supervisor/one-VM-child FX topology, so the selected FX is recognized as the same instance instead of `FX_INSTANCE_MISMATCH (different_fx_copy)`. Genuinely different copies still fail closed and now report the selected and running paths.


### Changed

- Replace the tall global FX info block with a compact FX status bar (name, version, detected/running state, Manage FX) and move path, gvproxy, SHA-256 and preflight diagnostics into FX Manager → Details & resource verification. Remove the duplicated FX version/path/status from the Dashboard runtime card and reorder the page around the hero and launch actions.


### Fixed

- Repair `PROTOCOL_ERROR · get_logs`: the native core now reports the `native_core_session` log source that the UI validates, and environment detection runs per method so one failed probe no longer blanks macOS/architecture/native-runtime and every other panel.
- Restore the App icon and asset catalog in Debug and Release: the resource-copy build phase no longer deletes the compiled `AppIcon.icns`/`Assets.car` and now also restores the ten `.lproj` bundles.
- Game launch no longer fails immediately with "FX not running": the launch path now auto-starts the verified FX once, waits for Guest, waits for Steam login, then sends the game request, with cancellation and stage reporting. Connection-only actions still require an already-running FX.
- Remove legacy Python Bridge wording (Bridge status, latest Bridge error, "Python executed the Bridge", "requires Python 3.9", Node runtime requirement) from the ten-language resources and the Logs source label.

### Added

- Release resource-integrity gate (`native-app/script/check_release_bundle.sh`): icon, asset catalog, ten languages, bundled gvproxy SHA-256, Sparkle, bundle identifier, version, architecture, no Python/Bridge, and code-signature verification.
- SwiftUI ↔ Native Core integration checks covering the log source contract, system info, environment, dependencies, FX discovery, catalog, configuration and fail-closed launch without a selection.


### Changed

- Replace the Python Bridge with a **Swift Native Core**. FX discovery, launch-resource integrity, launcher settings, scoped CPU/memory/Vulkan preferences, diagnostics, logging and the FX/Guest/Steam/game launch path are implemented in Swift. The original script directory and Node.js are no longer required at runtime.

### Removed

- Remove the bundled Python bridge, `legacy_operations.py`, `core_adapter.py` and the Python packaging build phase. No Python interpreter is invoked by the app, build or runtime.

### Fixed

- Reject symlinked or tampered bundled launch resources (gvproxy) with pinned SHA-256, and report a missing/hash-mismatched resource explicitly instead of launching.
- Persist launcher settings with revision guarding, a private backup and atomic replacement; restore requires confirmation and keeps a pre-restore copy.

### Known issues

- Live FX start, Guest authentication, Steam start, game launch, main-menu, EAC and multiplayer were **not** verified in this change. Their automated checks and host preflight do not prove gameplay.
- Rewriting real FX preferences requires a stopped FX; live apply/restore was not executed while FX was running.
- Distribution remains blocked: the Release app is ad-hoc signed and not notarized (no Developer ID / EdDSA publishing configuration). Code integration is not an end-to-end upgrade acceptance.


### Fixed

- Share launch-resource validation between inspection and execution, with exact paths and expected/actual SHA-256. Freeze the selected FX path throughout launch. Accept intact bundles signed by the verified FX publisher while retaining all original profile/process/Guest guards. FX 1.9.4/1.9.8 path and integrity checks do not establish gameplay compatibility.

### Added

- Integrate FX selection V2 and automatic selection V2.1: one shared, persisted default for FX management, overview and launch. Auto-select a sole identity/path-verified candidate; preserve valid manual choices; revalidate missing, moved and updated installations.
- Pass the selected FX path to the guarded existing backend. Resolve helper/gvproxy resources separately and avoid repeated FX pickers. Keep original executable hash, configuration, target and launch checks; selection never starts a game or proves launch compatibility.
- Synchronize ten languages, paired READMEs and real App screenshots. Add isolated selection, persistence, discovery, resource-resolution and preflight regression checks; no live game/Guest acceptance.


- Native SwiftUI + AppKit interface: six pages (Dashboard, Environment, FX Manager, Game Performance, Logs, Settings), Cmd+1…6 navigation, dark/light/system appearance, and the official project icon.
- Bounded host/FX discovery and validated configuration editing with revision checks, backup and atomic replacement.
- Searchable, filtered, bounded and redacted logs, plus diagnostic report export.
- Read-only hardware detection (chip/CPU/GPU/memory/macOS) and current FX preference baseline comparison in Game Performance.
- GUI-driven FX/SSH actions: connect, read-only Guest inspection, original-entry FX/Steam start and the existing game-launch panel.
- Historical preview implemented optional credential remembering; superseded by the memory-only candidate above. No current credential-store access remains.
- Manual anonymous Native-release checks and a guarded signed-manifest download backend; official Sparkle remains the only installer. Appcast history is signature-verified before release preparation. Production automatic update installation remains unavailable without trusted distribution setup.
- Scoped, preview-confirmed FX 1.9.4 preference editing, verified backup/restore and external-change protection; stopped pinned FX required. Inferred recommendations remain read-only.
- Real English and Simplified Chinese screenshot sets, provenance hashes and documentation checks; the release-check Actions code is preserved as an inactive template under docs/ci.
- Native resources cover all ten original languages; translation naturalness still needs human review.

### Known limitations

- No signed/notarized installer or GitHub Release exists; `0.1.0` is a development preview.
- Safe FX stop/restart and validated automatic performance recommendations remain unavailable. Saved settings are not proof of runtime adoption; the original launch preflight may reject custom values.
- Ground missions, independent EAC acceptance and multiplayer remain unverified.

### v1.0.2 — 2026-11-15

- Add original MOTR7 artwork to setup and launch workflows and an artwork credit in Settings; preserve the Dashboard hero and shared header.

- Move snapshot refresh into a shared content-area action on Environment, FX and Logs; avoid repeated resource hashing during FX view updates. Add shared UI design standards and disable first-run rescan during tasks.

- Detect the known FX 1.9.9 stock FEX incompatibility and restore the original FEX tree if candidate activation fails.

- Add MOTR7 artwork and credits to setup and launch, and unify refresh controls.
- Improve detection of the known FX 1.9.9 stock FEX incompatibility and recovery after failed candidate activation.
- The published update ZIP is rejected by v1.0.1 archive safety checks. Use the DMG for this upgrade.

### v1.0.1 — 2026-11-14

- Stable in-app updates verify Ed25519 and SHA-256, download once, install and restart automatically, and roll back on startup failure.
- Appearance persists across restarts. Upgrade once from v1.0.0 using the DMG.

### v1.0.0 — 2026-11-14

Stable release: App version `1.0.0`, build `2026111403`, macOS 14+ arm64. Reuses the existing Release DMG built from `4119d65e64468afaa763cf8ffc134a34786bb83f`; no rebuild or version change.

- Added: Native SwiftUI dashboard, shared guarded launch/setup workflow, environment and FX management, logs, scoped performance controls and ten interface languages. Target-bound SSH/sudo roles and encrypted local credential storage are included in this artifact.
- Fixed: Launch retry after completion/cancellation, unified launch progress, loopback Steam API forwarding conflicts and update archive integrity revalidation. Reviewed historical RF components were restored only in the authorized FX 1.9.9 test Guest.
- Compatibility: Ad-hoc signing; no Apple Developer ID signature or Apple notarization. Gatekeeper may block downloaded copies. Download the DMG, compare its SHA-256, open it and drag the App into Applications. If blocked, use macOS Privacy & Security → Open Anyway for the verified download.
- Evidence: Existing package reports record arm64 Release validation, DMG mount/install-copy and independent installed-process startup. GUI launch and user-confirmed menu/ship were recorded for the FX 1.9.9 test environment; this is not a general compatibility guarantee.
- Known limitations: Single-player, EAC/multiplayer, fresh SteamOS/FX runtime/Proton deployment, credential restart/identity matrices and complete Sparkle installation/rollback/relaunch remain unverified. The bundled public update service is disabled/unconfigured. Production FX 1.9.12 was only inspected offline. Safe FX stop/restart remains unavailable. Existing bilingual screenshots are historical Debug captures, not final release captures. No functional tests, live environment changes or new screenshots were performed for this publication.

DMG SHA-256: `59730d98f3a4c358ca335da481d170f57c452d075728441147aa38723c50a478`
