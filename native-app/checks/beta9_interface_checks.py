"""Beta.9 integration guards in addition to the behavioral audio checks."""
import json
import pathlib
import re
import unittest

APP = pathlib.Path(__file__).resolve().parents[1]


class Beta9Interface(unittest.TestCase):
    def read(self, path):
        return (APP / path).read_text(encoding="utf-8")

    def test_dashboard_compacts_after_fx_and_theme_never_touches_runtime(self):
        dash = self.read("Views/DashboardView.swift")
        self.assertRegex(dash, r"(?s)launchControls\s+fxControl\s+ViewThatFits.*?cityBanner")
        for setting in ("InterfaceTheme", "VisualEffectControls", "SoundControls", "selectInterfaceTheme",
                        "setInterfaceSounds", "setBackgroundParticlesEnabled", "setDynamicBorderEnabled"):
            self.assertNotIn(setting, dash)
        store = self.read("Stores/AppState.swift")
        selection = store.split("func selectInterfaceTheme(", 1)[1].split("\n    }", 1)[0]
        for forbidden in ("scanFX", "startEnvironmentWorkflow", "observeFX", "refresh", "selectDXMT"):
            self.assertNotIn(forbidden, selection)

    def test_semantic_colors_are_not_theme_colors(self):
        colors = self.read("App/DesignSystem/TacticalColors.swift")
        for name in ("success", "warning", "error", "unknown"):
            self.assertRegex(colors, rf"var {name}: Color \{{ adaptive\(0x[0-9A-F]+, 0x[0-9A-F]+\) \}}")
        self.assertIn("case annihilation", colors)
        self.assertIn("theme: InterfaceTheme = .superEarth", colors)

    def test_localization_covers_both_themes_and_audio(self):
        catalogs = json.loads(self.read("Resources/native-locales.json"))
        self.assertEqual(len(catalogs), 10)
        options = ("ui.sound.theme.command", "ui.sound.theme.hologram", "ui.sound.theme.mechanical")
        for lang, strings in catalogs.items():
            with self.subTest(lang=lang):
                for key in ("ui.theme.basic", "ui.theme.title", "ui.theme.superEarth", "ui.theme.annihilation",
                            "ui.audio.enabled", "ui.audio.volume", "ui.sound.theme", *options,
                            "ui.sound.preview", "ui.sound.stop", "ui.fg.official", "ui.fx.upgrade"):
                    self.assertTrue(strings.get(key))
                self.assertEqual(len({strings[key] for key in options}), 3)

    def test_settings_has_one_interface_panel_in_order(self):
        settings = self.read("Views/SettingsView.swift")
        panel = settings.split('state.t("ui.166")', 1)[1].split('.accessibilityIdentifier("settings.interface")', 1)[0]
        self.assertNotIn("TacticalPanel(", panel)
        items = ["ui.theme.basic", "InterfaceThemeSection(state: state)",
                 "VisualEffectControls(state: state)", "SoundControls(state: state)"]
        for item in items:
            self.assertEqual(settings.count(item), 1)
        self.assertEqual([panel.index(x) for x in items], sorted(panel.index(x) for x in items))
        self.assertLess(settings.index("settings.language"), settings.index("settings.appearance"))
        theme = self.read("App/DesignSystem/TacticalTheme.swift")
        self.assertNotIn("dashboard.visualEffects", theme)
        self.assertEqual(theme.count("state.resetVisualEffectTuning"), 1)
        self.assertLess(theme.index("tuningSlider(.particleSize)"), theme.index("state.resetVisualEffectTuning"))
        for control in ("settings.interfaceTheme", "settings.visualEffects.border", "settings.visualEffects.particles",
                        "settings.interfaceAudio", "settings.soundPreview"):
            self.assertEqual(theme.count(control), 1)
        for action in ("setInterfaceSounds", "setInterfaceVolume", "setInterfaceSoundTheme",
                       "toggleInterfaceSoundPreview"):
            self.assertNotIn("state." + action, settings)
            self.assertEqual(theme.count("state." + action), 1)
        self.assertIn("InterfaceSound.Theme.allCases", theme)
        self.assertIn(".disabled(!state.interfaceSounds)", theme)
        self.assertIn("state.canPreviewInterfaceSound", theme)
        self.assertIn(".onDisappear(perform: state.stopInterfaceSoundPreview)", theme)

    def test_final_red_brand_and_localized_super_earth_art(self):
        sidebar = self.read("Views/SidebarView.swift")
        self.assertIn('else { RedBadgeOutline().fill(red) }', sidebar)
        self.assertIn('nativeRedWordmark', sidebar)
        self.assertIn('alignment: theme == .annihilation || englishSuperEarth ? .bottom : .center', sidebar)
        self.assertIn('Image("SidebarLauncherLogoEnglish")', sidebar)
        self.assertIn('if englishSuperEarth { Image("SidebarArtworkEnglish")', sidebar)
        native = self.read("App/DesignSystem/TacticalTheme.swift")
        self.assertIn('1672 / 941 : 2172 / 724', native)
        footer = self.read("Views/DashboardView.swift")
        self.assertIn("private func battlefieldFooter", footer)
        control = self.read("App/DesignSystem/TacticalComponents.swift")
        self.assertIn("interfaceTheme == .annihilation, primary, enabled", control)
        self.assertIn("AnyShapeStyle(LinearGradient", control)

    def test_theme_preview_fills_original_three_to_one_artwork_bounds(self):
        view = self.read("App/DesignSystem/TacticalTheme.swift")
        card = view.split("struct InterfaceThemeSection:", 1)[1].split("struct RedCommandInsignia:", 1)[0]
        self.assertIn("Image(nsImage: preview).resizable().scaledToFill()", card)
        self.assertIn(".aspectRatio(3, contentMode: .fit)", card)
        self.assertNotIn(".frame(height: 64)", card)
        self.assertNotIn("Beta9ThemePreview", self.read("App/DesignSystem/TacticalColors.swift"))
        self.assertIn('state.t(choice.titleKey)', card)
        self.assertIn('checkmark.circle.fill', card)

    def test_review_overlay_and_release_bundle_are_independent(self):
        theme = self.read("App/DesignSystem/TacticalColors.swift")
        self.assertIn("com.lsjop.helldivers2fx.native.readme.", theme)
        self.assertIn('object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"', theme)
        self.assertIn('if review, FileManager.default.fileExists(atPath: privateArt.path)', theme)
        self.assertIn('Bundle.main.bundleIdentifier == LauncherDistribution.stableID && channel == "stable"', theme)
        self.assertIn('let product = stable || (LauncherDistribution.isBeta && channel == "beta")', theme)
        self.assertIn('guard product || review', theme)
        self.assertIn('return decode(resources.appendingPathComponent("BetaThemeArtworkV1"', theme)
        self.assertIn('"super_earth.png" : "annihilation.png"', theme)
        overlay = self.read("App/DesignSystem/TacticalTheme.swift")
        self.assertIn('.aspectRatio(3, contentMode: .fit)', overlay)
        self.assertIn('LocalThemeArtwork.image("hud_grid.svg")', overlay)

    def test_secondary_header_and_trend_use_selected_theme(self):
        components = self.read("App/DesignSystem/TacticalComponents.swift")
        header = components.split("struct TacticalPageHeader:", 1)[1].split("// Decorative marks", 1)[0]
        self.assertIn('theme == .annihilation ? "AnnihilationBridgeHeader" : "SuperEarthBridgeHeader"', header)
        backdrop = components.split("struct TacticalHeroBackdrop:", 1)[1].split("// Shared secondary-page bridge", 1)[0]
        self.assertIn('Image(TacticalPageHeader.artwork(for: interfaceTheme))', backdrop)
        self.assertIn('.scaledToFill()', backdrop)
        self.assertIn('.frame(width: size.width, height: size.height)', backdrop)
        self.assertIn('.clipped()', backdrop)
        self.assertIn('SoldierBackdrop()', backdrop)
        self.assertIn('TacticalParticleBackground(region: .header,', backdrop)
        self.assertIn('.tacticalHeroAnchor()', header)
        self.assertIn('TacticalBridgeHeaderLayout', header)
        self.assertIn('width / 3.65', header)
        self.assertIn('Text(title)', header)
        self.assertIn('titleScrim', header)
        self.assertNotIn('.scaledToFit()', header)
        self.assertNotIn('artWidth', header)
        self.assertNotIn('.shadow(', header)
        self.assertNotIn('interfaceTheme.hero', header)
        self.assertNotIn('strokeBorder', header)
        self.assertNotIn('SuperEarthSpaceHeader', header)
        for path in ["GamePerformanceView", "LogsView", "SettingsView"]:
            self.assertIn("TacticalPageHeader(title:", self.read(f"Views/{path}.swift"))
        trend = self.read("Views/DashboardTrend.swift")
        self.assertIn("theme: interfaceTheme", trend)
        self.assertIn("TacticalColors(scheme: dark ? .dark : .light, theme: theme)", trend)

    def test_full_bleed_chrome_visual_scope_and_log_disclosure(self):
        content = self.read("Views/ContentView.swift")
        self.assertIn(".backgroundPreferenceValue(TacticalHeroAnchorKey.self)", content)
        self.assertIn(".ignoresSafeArea(.container, edges: .top)", content)
        dashboard = self.read("Views/DashboardView.swift")
        self.assertIn(".tacticalHeroAnchor()", dashboard)
        launch = dashboard.split("private var launchButton:", 1)[1].split("private extension", 1)[0]
        self.assertIn(".tacticalLaunchFlow(enabled: state.canStartDashboardGame", launch)
        self.assertIn(".disabled(!state.canStartDashboardGame)", launch)
        self.assertIn("TacticalParticleBackground(region: .sidebar,", self.read("Views/SidebarView.swift"))
        logs = self.read("Views/LogsView.swift")
        self.assertNotIn("DisclosureGroup", logs)
        self.assertNotIn("LegacyOperationsView", logs)
        for control in ["refreshButton", "firstRunDiagnosticReport()", "copyButton", "exportButton", "filters"]:
            self.assertIn(control, logs)

    def test_native_border_clock_preserves_direct_vortex_rendering(self):
        effects = self.read("App/DesignSystem/TacticalVisualEffects.swift")
        self.assertNotIn("TimelineView(", effects)
        self.assertEqual(effects.count("DispatchSource.makeTimerSource(queue: .main)"), 1)
        self.assertIn("timer?.cancel()", effects)
        self.assertIn("gradient.type = kind == .card ? .conic : .axial", effects)
        self.assertIn("TacticalDecorationClock.shared.detach", effects)
        self.assertNotIn("NSHostingView", effects)
        self.assertIn("VortexView(emitter.system, targetFrameRate: TacticalEffectProfile.particleFrameRate)", effects)

    def test_restored_animation_waits_for_one_verified_game_observation(self):
        app = self.read("Stores/AppState.swift")
        startup = app.split("private func scheduleStartupGameObservation()", 1)[1].split("private func applyFXScan", 1)[0]
        self.assertIn("startupGameObservation?.take", startup)
        self.assertIn("savedSSHForReadOnlyObservation", startup)
        self.assertIn("self.observeGame(running: running, hostRunning: true)", startup)
        self.assertIn("observeFXConnection(initialDelay:", startup)
        self.assertGreaterEqual(startup.count("acceptsStartupGameObservation("), 3)
        self.assertNotIn("test_guest_sudo", startup)
        self.assertNotIn("refreshAutomaticCredential", startup)
        self.assertNotIn("clearSessionCredentials", startup)
        self.assertIn("selectedFXRunning == true && gameRuntime == .unobserved", app)
        core = self.read("Core/NativeCoreService.swift")
        reconnect = core.split("func reopenKnownGameObservation(", 1)[1].split("func observeLiveGame(", 1)[0]
        self.assertEqual(reconnect.count(".connectOnce("), 1)
        self.assertIn("requireKnownHost: true", reconnect)
        self.assertIn("disk_file_identity", reconnect)
        self.assertIn('binding["disk_guid"]', reconnect)
        self.assertIn("UUID(uuidString: lines[1])", reconnect)
        self.assertIn("pinnedEndpoint() == endpoint", reconnect)
        self.assertNotIn("connectWhileGuestStarts", reconnect)
        self.assertNotIn("officialCredential", reconnect)

    def test_game_mute_uses_runtime_lock_and_not_progress(self):
        store = self.read("Stores/AppState.swift")
        self.assertIn("gameRuntime.locked || (selectedFXRunning == true", store)
        self.assertIn("InterfaceSound.shared.setGameMuted(", store)
        observation = store.split("private func observeGame(", 1)[1].split("private func suspendGameMaintenance", 1)[0]
        self.assertNotIn(".play(", observation)
        self.assertIn("!launchGame || self.environmentWorkflow.phase == .failed", store)


if __name__ == "__main__":
    unittest.main()
