# Theme and interface sound resources

## UI boundaries

Annihilation is the default for new profiles. Keep its original top hero, composition, treatment and layout. Annihilation uses the same native components and interaction tree, with its own durable palette and three named images. Use the selected brand accent for selection, button, tint and progress, never in place of the established status colors. Missing required theme assets fall back to Super Earth. Decorative grids and watermarks must be static and noninteractive; run layout and accessibility checks in both appearances and with Reduce Motion.

Use the two approved 2172 × 724 files from BetaThemeArtworkV1. Fill matching 3:1 preview frames in Settings without distortion or visible bars. Keep the reviewed distribution pack identical for Stable release, Stable Debug and isolated UI captures. Preserve the separate Debug-only opt-in review overlay. See the [resource inventory](../visual-baselines/v1.7.0/resources.json). Use actual windows for the dark Chinese and English README evidence. Keep concept art and reference material outside the App. Keep screenshots with private information out of source control. Compress the adopted assets for their rendered size without baking in layout, status, or labels. Use existing brand art if bytes match.

## Provenance and distribution

| Input | Use | Redistribution |
|---|---|---|
| Existing black/gold catalog and `SidebarSuperEarthEmblem` | Original images unchanged; emblem reused for the watermark | Retain prior source/license scope. |
| User-supplied `HELLDIVERS2-FX-Theme-Artwork.zip` | Historical local-only red candidates, removed from Beta.9 working candidate | Not cleared for public distribution. Do not include the old promo crop, old preview crops or a local Git ancestor containing them in any ref pushed to GitHub. |
| User-supplied `HELLDIVERS2-FX-Beta9-Refinement-Pack.zip` | Beta.9 shipped the eight original procedural V2 WAVs byte-for-byte. The supplied three illustrations were reviewed locally and are not included. | V2 sounds are original procedural synthesis and the owner directed their use in Beta.9; no game samples. Rights not established for their supplied red scenes / adapted branding. |
| User-provided V3 original WAVs | Beta.10 local audition candidate; replace V2 in the local App, not in the immutable Beta.9 release. | No original gameplay samples per the supplied README; final cue selection and any public release remain pending. |
| [New independent artwork generator](generate-beta9-original-red-art.py) and native SwiftUI marks | Three original native-resolution red-twilight scenes, an original silver badge and plain FX text. No game imagery or logo recoloring. | Project-original procedural geometry without external source assets; public candidate uses these images and corresponding screenshots. |

Record the original and used hashes for any later asset substitution. Compare an actual App with a matching Beta.8 payload configuration; compare final DMG/update sizes only after authorized packaging. Never include ZIPs, previews of unused drafts, game samples, or synthesis code in the App.

## Audio

### v1.6.6 Stable

[Compare the three sets locally](interface-sounds.html) in a checkout. Each column has ten short effects in the same event order. The launcher loads only the selected theme. The original eight clips remain available from the v1.6.5 tag. Keep the existing sound switch and gain. A missing theme selects the command terminal. The default gain remains 25%.

Three original OpenAI Sound effects sessions supplied independent source material. No reference audio, game sound, dialogue, music or external sample pack was used. The command terminal combines steel contacts with a bass power envelope, the hologram uses light impulses and glass sweeps, and the mechanical console uses physical latches, damped resonance and filtered air. The [renderer](render-interface-sounds.py) pins each source hash, selects separate transients, and defines each event's timing, layers, gain and fades. It produces 48 kHz mono PCM16 files without metadata. The project uses the generated effects under the output provisions of the [OpenAI Terms of Use](https://openai.com/policies/terms-of-use/) and [Service Terms](https://openai.com/policies/service-terms/). No claim of exclusivity is made.

Private takes and continuation files stay under the ignored native-app/build/AudioSources directory in this worktree. To reproduce locally, run `python3 docs/development/render-interface-sounds.py native-app/build/AudioSources /path/to/new-directory`. Compare all 30 digests with the tracked files in native-app/Resources/InterfaceSounds. When revising a set, audit the listening panel, update the installed digest in script/ui_release_gate.py and run the sound and UI checks before packaging. Only the finished clips are required for a checkout or CI build.

Use one `InterfaceSound` and native playback channel. An accepted action gets one immediate cue and may get one separate terminal result. Startup is once per process; controls play only on user actions, and automatic refresh, probes, reconnections and progress are silent. Stop active playback if disabled, volume reaches zero, or gameplay becomes muted. Existing observed game state and the held runtime lock own muting; do not add game detection or change the OS output device, any microphone route, or game sound. Store selected theme, sound enable/volume in the invoking bundle’s standard preference domain; do not import this trio across Beta and Stable.

For focused local testing use the existing native build and `InterfaceSoundChecks.swift`, `beta9_interface_checks.py`, and the guarded real-window capture path. Decoding and policy tests do not establish what the user heard.

Beta.10 used archived V2 versus exact V3 WAV measurements and the App audio path, not game audio or a listening judgment. See the [original audio research boundary](../reports/beta10-game-ui-audio-research.md) and the [candidate audit](../reports/v1.6.0-beta.10-AUDIT.md).

## Local Beta.10 visual review

The owner-supplied V2 archive may be staged strictly for the owner's private review on the Mac. First build an isolated `com.lsjop.helldivers2fx.native.readme.*` arm64 Debug app under a temporary directory with updates disabled. Run `python3 native-app/script/stage_local_theme_artwork.py <V2 ZIP> <review App>` and ad-hoc sign the review copy. The stager pins the eight files and native image dimensions, and never copies the ZIP, manifest, README or reference UI render into the App. Reference art is not a UI background. All standalone bitmaps preserve their proportions. Use `capture_readme.py --interface-theme-shot` to inspect each theme at the existing window size.

Use both 2172 × 724 independent preview images in a 3:1 tile only with the verified local review overlay. The Black/Gold hero, sidebar, native insignia and city footer remain the prior assets; only its **preview** changes. Keep the red battlefield, silver crest conversion and red FX badge render in the review lane. Never add private PNG/SVG bytes, screenshots or ZIPs to Git, README images, CI, App distributions or release assets. Existing original red artwork is the default without the overlay. Public replacement needs positive rights evidence, or redistribute the cleared fallback instead, and reaccept the corresponding visuals.

Beta.10 used V3 in the App. The separate original V4 audition is a comparison draft, not a game asset and not a renamed V3 pack. Leave research recordings, all audition media and synthesis source outside the App.

The local `2026120907` red hero uses one opacity mask, starting at a 5% image contribution, not a 5% text-safe width. Compare the actual white title over the flag and city at the unchanged Dashboard size. The independently supplied fleet footer still needs the exact accessible original; do not substitute the repeated flag scene, the publicity crop, the older low-poly scene, or a different generated pack for the requested visual. Hold the public build for the verified original and remix/redistribution rights, including the supplied brand mark derivatives and captures.

The owner's subsequent standalone PNG attachments resolve the original-file blocker. For the final review use both `--flag-hero <flag battlefield PNG>` and `--fleet-footer <flying-saucer fleet PNG>` on a fresh isolated bundle; the exact dimensions and role-specific hashes are pinned in the stager regardless of incoming file name. Neither older V2 hero/footer nor the newer V3 pack is staged over the selected pair. Sidebar, preview, HUD and mark resources keep their V2 bytes. This is a private visual review, not clearance for public source, captures or packages.

## Beta.10 approved source promotion

The project owner subsequently confirmed project-created artwork (including GPT-assisted illustrations/previews) and authorized source, README and screenshot, release, installer, and full/delta update distribution. The exact staged review images are now pinned by the Beta assembly gate in `native-app/script/stage_beta_theme_artwork.py`; a clean isolated Release Beta verifies all six art payloads and excludes the private overlay. The two brand source PNGs are byte-identical to the already tracked SidebarFXBadge and SidebarSuperEarthEmblem catalog entries and are reused instead of duplicated. Their runtime tint is presentation only; project rights do not transfer third-party marks or imply an official grant. Existing fallback and secondary-page art are retained to preserve other build identities and existing secondary pages. Only the six approved files enter the Beta-only resource directory; the archive, unused review work, reference UI, audio previews and raw game audio do not.
