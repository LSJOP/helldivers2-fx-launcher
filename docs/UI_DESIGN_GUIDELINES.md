# UI design guidelines

Read this document before UI development. Reuse the implementation in `native-app/App/DesignSystem/TacticalComponents.swift` and its `TacticalColors` and `TacticalTypography` definitions as the source of truth for colors, typography, spacing and sizing. Avoid copying token values into documentation or new views.

## Visual language and layout

Keep the dark HELLDIVERS 2 tactical identity, yellow emphasis for primary actions, clear information hierarchy and restrained decoration. Use `TacticalPageHeader` for secondary-page titles and the existing dashboard presentation for the overview. Keep action controls in content areas, aligned consistently, and use adaptive layouts for narrow windows and long translations. Use `TacticalPanel`, metrics and status badges for related evidence; distinguish unchecked, checking, success, warning, failure and uncertainty without inventing health. Approved reference images guide composition and tactical details, while actual service evidence determines all text, actions and states. Reuse `TacticalFlowMark` and `TacticalFlowStep` for restrained numbered and angled accents.

## Navigation and workflow composition

The sidebar order is First-Run Setup, Dashboard, Game Performance, Logs and Settings. Keep icons, names and the left-to-right gold selection gradient with a fine border. Derive Command shortcuts from `Page.navigationPages` and expose them through tooltips and the menu. Keep navigation labels free of numbers. The expanded sidebar shows the supplied white winged HELLDIVERS 2 logo, inclined yellow FX badge, localized product name and actual bundle version in a capsule. Keep the sidebar charcoal in both themes. Reserve the lower 40–45% of a default window for the supplied soldiers and flag with the combined Super Earth wordmark. Blend both edges of the artwork and preserve its proportions. Reduce decorative space before constraining navigation. Keep the sidebar width and artwork anchor independent of page layout, local controls and telemetry. Keep native window controls and sidebar collapse. Open First-Run Setup for a fresh profile and Dashboard on later launches. Dashboard owns FX scanning, selection and controls. Setup and one-click launch share environment validation and repair. Dashboard Network owns network refresh and SteamOS IPv6. Settings owns SSH, sudo and connection credentials. Logs retains technical evidence.

Compose welcome and verified setup completion as related command-terminal scenes. Present game launch inline in the Dashboard with a single primary button, current stage, completed-step progress and a short actionable error. Use a clear primary heading, evidence-bound status, a prominent real action, the complete large right-hand artwork and reusable tactical background and lower-left hazard detail. Distinguish pending, active, completed, failed and cancelled from the actual workflow state. Reference images guide visual hierarchy only; do not introduce fictional states or actions.

## Overview and FX controls

Keep the licensed hero, yellow game-launch action and existing FX controls. Place four summary cards beneath the hero. Use yellow icons, readable values with smaller units, monospaced digits and evidence-based status capsules. Align Graphics Mode configuration with the active detail on wide windows and stack both on narrow windows. Share the overview card surface with FX Controls. Keep scrolling and size cards to the translated content.

- Memory shows used and total memory, a neutral usage proportion and the pressure measured by macOS. Normal is green, elevated pressure yellow, critical pressure red and unavailable evidence gray.
- Graphics Mode reports actual DX11/DXMT or DX12/VKD3D evidence from the current game process. Distinguish applied, applying, waiting for application, unverified and error. Preferences and Guest configuration are separate from renderer evidence. Reuse read-only process observation.
- Network shows the separately observed IPv4 and UDP states, probe RTT, valid probe loss and overall status. Keep Multiplayer bound to the existing host and available Guest evidence and clarify the scope. Network remains advisory.
- Memory Management and Network Status are independent cards, with Memory selected at startup. Only the top Memory and Network cards switch the detail. Show a yellow selection border and keep runtime status in its own capsule or light. Repeated selection keeps the current card without restarting checks.
- Memory Management keeps reclaim in its header and the automatic option below the measurement area. Include actual pressure, swap and compressed memory, and a bounded trend from the existing monitor. Keep the existing reclaim ownership and policy.
- Network Status keeps refresh in its header, the established time ranges with five minutes as the default, the probe RTT, loss, jitter and SteamOS IPv6. Show unavailable measurements explicitly and preserve gaps in charts. Keep path, endpoint and service diagnostics in Logs. Failed probes alone provide insufficient evidence for a loss percentage.
- Graphics configuration uses full-width Proton-JE and Proton-FX capsules. Proton-JE provides its DirectX switch and observed version. Proton-FX provides fixed DirectX 11 (DXMT), observed version and independent update status and actions. Keep version capsules passive, with a separate menu for applicable maintenance. Preserve running-state locks, target-bound Steam mapping and rollback.

List FX instances by verified path and reuse `FXSelectionManager` and its incomplete-scan and persisted-selection rules. At most three cards occupy a row and narrow windows wrap. Render selection separately from runtime evidence. Keep rescan, manual location, safe FX launch and the existing availability and error controls. Keep integrity and compatibility checks in shared services. Decorative frames can use existing scalable shapes or supplied stretchable assets.

The v2 supplied kit SHA-256 is `892c9d8b576b424a0ca4202ab223cdffea6e673099107981ff3c259f550a5465`. Its transparent assets used here are FX panel, selected and idle frames, FX cube and watermark, three evidence icons, command globe and hazard stripes. The original v1 kit SHA-256 is `1278068eeff5a1b6752900bdb2a3cf4e2c83eaa5fd4424865cc806a24d02c8fd`; its `super_earth_horizon` is an original auxiliary illustration and does not reproduce the reference's photographic city. The v2 `raster_reference_only` files are cropped reference screenshots and must not ship as art. The historical V002 reference contains no clean soldier or city layers. Use its original hero only in the Dashboard banner and use the later standalone artwork in the sidebar. Unused vector/PNG variants remain in the supplied kit; use only those needed rather than duplicate equivalent geometry. Third-party attribution and permission remain recorded below.

## Dashboard V002

Use the [V002 reference and tokens](design/Dashboard_UI_V002/README.md) for the combat and archive themes. Shared SwiftUI tokens own color, interaction surfaces and control geometry. Use fine vector strokes for the command panel and instance cards. The selected badge and operation target describe the path-bound selection, while status indicators retain service-evidence semantics.

At content widths below 760 points, show up to two status columns, one FX instance column and adaptive action rows. Collapse the sidebar to 64 points at narrow window widths and retain accessible names, tooltips and keyboard shortcuts. Keep the existing soldier hero in a shorter banner. Fade in the supplied soldier artwork when the sidebar has enough room for it and the full navigation. Use the standalone Super Earth emblem in collapsed-icon mode and the combined wordmark in the expanded sidebar.

## Artwork and attribution

Keep the Dashboard hero unchanged unless explicitly requested. The shared `TacticalPageHeader` starfield, Earth sunrise, Super Earth emblem, left title and yellow divider are protected; do not replace or cover them with new illustrations. Use `TacticalFlowArtwork` for the first-run welcome, setup completion and game-launch preparation flows: it places artwork at a shared adaptive right-hand width and inset, hides it when controls need the space, and follows each source's aspect ratio without large empty bands. Different source proportions require different heights to show complete works without cropping. Center the initial window using the active screen’s visible frame, leave room for all three columns, and respect subsequent user resizing and window restoration. At narrower widths, shrink the right-hand image before hiding it. Navigation and workflow changes keep the window size. Preserve original artwork and aspect ratio; never crop, recolor or modify it without authorization. Keep secondary-page artwork limited to the existing approved headers. Decoration must not obscure text, compress controls or block actions. Record third-party authorship and permission, and visually review substantial changes with real App screenshots.

MOTR7 illustrations were supplied by the user for this App with permission attributed to the artist; the bundled JPEG files are unmodified copies. The user did not provide a general redistribution license. Use Democracy for welcome, Super Earth for completed setup and Soldier for game-launch preparation. `MOTR7Democracy.jpg` SHA-256 `ad891db7b12c024302dab5c3aecab3e52a0dd64e541509a9b0d272245b0e16db`; `MOTR7SuperEarth.jpg` SHA-256 `26fa9dda25faf193d8ea20e1a31f0c05a1ec15570dddd36c11af1e9c4f2d738c`; `MOTR7Soldier.jpg` SHA-256 `02587ff4d4be42575a15bb9f65d1419503e8dcc7b34a4b1e2aee55d43ffe3acf`.

The completion presentation requires a real completed setup and an inspection plan bound to the currently selected FX and Guest boot; it lists the plan's own observations. Game-launch progress displays actual completed workflow steps and live service state, preserving cancellation, error and retry controls. A process, fixture or screenshot cannot establish game, EAC or multiplayer acceptance.

## Actions and refresh

Use `TacticalButton` and `TacticalButtonStyle` for primary and secondary actions, preserving hover, pressed, focus, disabled and loading feedback. Convey success and failure using actual service results. Avoid duplicate actions. Prefer event-driven updates and existing detection actions over independent refresh. When an independent snapshot refresh is necessary, place `TacticalRefreshButton` at the right of the content toolbar; it uses existing AppState and TaskManager, disables repeat requests and displays progress. Scoped scans and global snapshots have different purposes and must be labelled accordingly. Keep page titles free of actions. Card headers can contain actions scoped to their card, such as Reclaim or Refresh.

## Loading and dialogs

Use the shared button loading state or a native progress indicator for ongoing work; bind it to the existing service/task state. Show real errors and recovery options. Enter SteamOS credentials on the Settings page. Other pages show credential failures inline with a Settings action. Reserve sheets and dialogs for target selection, important conflicts and consequential confirmation. Show active reads and connections with a progress indicator or neutral text. Settings card order is Interface, SSH connection, Credentials, Software Update, configuration backup, then About and credits.

## Localization and accessibility

Maintain all ten existing languages through the localization resources. User-visible product names are `绝地潜兵2 FX启动器` and `HELLDIVERS 2 FX Launcher`; `HELLDIVERS2FXLauncher` is the Swift module name. Avoid hardcoded user-visible prose; test long text at narrow widths without truncating meaningful information. Ordinary visual iterations review Chinese and English in both themes and window widths; widen the review for localization-system or other-language layout changes. Label controls for VoiceOver, hide decorative icons and artwork, preserve keyboard focus and shortcuts, and do not convey status by color alone.

## New page checklist

- Read AGENTS.md and this guide; reuse shared components and design tokens.
- Check title, margins, action placement, card hierarchy and narrow layouts.
- Check for duplicate actions and determine whether refresh is necessary.
- Verify hover, pressed, disabled, loading, success and error states where applicable.
- Check VoiceOver labels, keyboard navigation and all ten language resources; review Chinese and English layouts and widen the review where appropriate.
- Build and run appropriate tests; inspect real App screenshots for substantial visual changes and report any missing verification honestly.

## Dashboard V003

Use the shared scroll-indicator modifier at scene and sheet roots, in the nested log view and in editors. It combines SwiftUI’s hidden-indicator preference with window-scoped AppKit scroller flags. Keep the scroll containers, selection and scrolling behavior active. Use the Dashboard content width to reduce the hero and status-card height in compact layouts. Keep the full-width emblem asset in the compact sidebar and retain the existing safety confirmation with concise copy for FX launch.

## Dashboard interaction

Use shared SwiftUI surfaces, status capsules, data typography, chart rendering and separators. Keep detail transitions around 180 ms and align each independent detail with the configuration card in its own row. Reuse proven navigation, launch and FX animations and honor Reduce Motion locally. Keep telemetry refreshes scoped to the affected controls and avoid decorative loops, duplicate tasks and new high-frequency timers. Preserve existing monitoring cadence and use bounded history. Use the five reference images for visual decisions only. Settings keeps release highlights with Software Update and the project link in About. For focused iterations, verify the changed areas once with the real App and reuse matching CI and earlier functional evidence.

### FX controls and launch feedback

Keep the FX title clear. Give each instance one configuration status and the existing yellow selection indicator. Put scoped management below the instances and discovery at the trailing edge, wrapping without narrowing labels below the window minimum. Show launch progress in the same full-width action using actual stage data and Reduce Motion. The sidebar art may fade; do not change the upper-right hero through this layout work. Capture only dark Chinese and English actual app windows for this Beta.
