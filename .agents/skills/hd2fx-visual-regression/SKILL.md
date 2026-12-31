---
name: hd2fx-visual-regression
description: Compare HELLDIVERS 2 FX Launcher SwiftUI or packaging changes with accepted Stable visuals. Use for scoped artwork integrity, real macOS window captures, visual regression diagnosis and authorized baseline maintenance.
---

Run commands from the launcher checkout. Read AGENTS.md and the relevant section of docs/UI_DESIGN_GUIDELINES.md. Identify the last accepted release and any later user-authorized differences. The initial references in docs/visual-baselines/v1.7.0 come from the unmodified signed Stable App. The entire left 240 points of every capture record the sidebar in the corresponding state.

## Choose the smallest useful comparison

- For backend changes use `python3 -IB script/ui_release_gate.py --visual`. It verifies source files, catalog mappings, dimensions and native decoding. Reuse a matching run.
- For packaging or artwork, append `--app "$APP"` to check the actual extracted App, including bundled files, compiled images, icon, marks and loader dependencies. Verify the existing signature and archive provenance separately.
- For one page, use `--pages settings` or the affected subset of dashboard, performance, mods, logs, settings. Use both themes for shared styling. Omit the page and theme selectors for the full matrix. Capture only the affected set, unless the change crosses more surfaces.
- Use existing Debug SmokeRunner captures for interactive or minimum-size checks. Confirm the approved public art pack is present. Do not stage an unpublished overlay in a distribution build.

## Signed window comparison

Use a fresh extracted copy of the trusted, verified Stable package under the ignored evidence directory. Do not point at an installation, the play profile, a running session or another worktree. Check for competing use first. The script launches its own signed App under a private profile with a process and disk boundary, no FX or network, and uses per-PID Accessibility navigation and native window capture. It requires existing screen and AX access. It cannot grant access. Reuse matching captures where available.

```sh
APP="$PWD/evidence/candidate/HELLDIVERS 2 FX Launcher.app"
OUT="$PWD/evidence/visual-review"
python3 -IB native-app/script/capture_visual.py --app "$APP" --output "$OUT" --pages settings
python3 -IB script/ui_release_gate.py --visual --app "$APP" --compare "$OUT" --pages settings
```

Keep identical page state, 1180 × 850 points, 2× backing, dark appearance and Simplified Chinese. Logs use the Host FX query to avoid transaction details. Inspect the originals for private information before sharing. Missing captures, incompatible states or missing permissions mean incomplete evidence. A local screenshot check never requires the game.

For the authorized v1.8 settings move, expect language and appearance, both previews, effects, then sounds in the same card. Check that Dashboard has no second theme selector or gap. Follow the preview frames after the move. Each card measures 431 × 176 points at this window size. Check the two built-in MOD covers at 443 × 86 points in Featured with remote imagery absent. Preserve the original aspect ratio, category badges and borders. New filters and the offline notice can move the row. Record that displacement separately from changes inside the covers. For an overlay, use a separate capture of its open state and compare the ordinary page with it dismissed.

For MOD tab changes, include `--pages mods --mod-tabs` in the capture. The tool switches tabs in the same window and compares the toolbar, selector, site menu, refresh, more menu and FX status frames to within half a point. It writes additional images and measurements alongside the comparison. Keep these out of the reference manifest. Check compact widths and longer translations when labels change. With macOS scroll bars set to Always, compare a long list and the short Local Import tab for a changing scroll gutter.

## Diagnose differences

Read the failed filename, region and fraction of points changed. Selection excludes live telemetry, changing rows, title-bar controls and animation bands. Compare both original windows as well. Confirm new controls work, titles, logos and decorations are present, and dynamic content is appropriate. For settings the checker follows actual accessibility frames, retaining original card sizes and separately checking each image edge. Keep both complete 2172 × 724 previews. Check the smaller layout if sizing code changed.

Trace changes with `git diff <reference-commit> -- native-app/Assets.xcassets native-app/BetaThemeArtworkV1 native-app/App/DesignSystem native-app/Views native-app/script/stage_beta_theme_artwork.py`. Compare the staged public pack, Assets.car and NSImage decoding before changing layout. A missing pack once affected the sidebar, marks, dashboard and previews together. Fix the cause locally, keep approved feature changes, then recheck only affected evidence. Record intentional differences and remaining unknowns in the existing task entry.

## References

The checker reads fixed manifests and has no update mode. Keep candidate evidence outside docs/visual-baselines. Only after the user explicitly adopts a new reference, save its unedited windows in a separate versioned directory, record provenance and frames from capture_visual.py, update asset paths, uses, dimensions and SHA-256 from the corresponding release, then point the checker at the new pinned manifests. Preserve previous references. Never change the baseline, exclusions or limits just to make a failure pass.
