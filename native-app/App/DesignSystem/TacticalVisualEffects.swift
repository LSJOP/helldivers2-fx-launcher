import AppKit
import OSLog
import SwiftUI
import Vortex

/// Pure, independent gates. A suspended effect is absent from the view tree,
/// not transparent: its timeline stops and its presentation state is released.
struct TacticalVisualEffectActivity: Equatable {
    var border = false
    var particles = false

    init(borderEnabled: Bool = false, particlesEnabled: Bool = false, windowVisible: Bool = false,
         sceneActive: Bool = false, gameplayBlocked: Bool = false,
         reduceMotion: Bool = false, reduceTransparency: Bool = false) {
        let eligible = windowVisible && sceneActive && !gameplayBlocked && !reduceMotion
        border = eligible && borderEnabled
        particles = eligible && particlesEnabled && !reduceTransparency
    }

    func flows(onSelectedCard selected: Bool) -> Bool { border && selected }
}

private struct TacticalVisualEffectKey: EnvironmentKey {
    static let defaultValue = TacticalVisualEffectActivity()
}

private extension EnvironmentValues {
    var tacticalVisualActivity: TacticalVisualEffectActivity {
        get { self[TacticalVisualEffectKey.self] }
        set { self[TacticalVisualEffectKey.self] = newValue }
    }
}

extension View {
    /// Install once at the window root. Includes decorations already applied to content.
    func tacticalVisualEffects(borderEnabled: Bool, particlesEnabled: Bool, gameplayBlocked: Bool,
                               windowVisible: Bool = true) -> some View {
        modifier(TacticalVisualEffectLifecycle(borderEnabled: borderEnabled, particlesEnabled: particlesEnabled,
                                               gameplayBlocked: gameplayBlocked, externallyVisible: windowVisible))
    }

    /// Call only on cards within an exclusive selection group; destination keeps
    /// its own static selected outline regardless of animation availability.
    func tacticalSelectedCardFlow(isSelected: Bool, cornerRadius: CGFloat, selectionID: String = "card") -> some View {
        modifier(TacticalSelectedCardFlow(isSelected: isSelected, cornerRadius: cornerRadius, selectionID: selectionID))
    }
}

private struct TacticalVisualEffectLifecycle: ViewModifier {
    let borderEnabled: Bool
    let particlesEnabled: Bool
    let gameplayBlocked: Bool
    let externallyVisible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @State private var windowVisible = false

    func body(content: Content) -> some View {
        let activity = TacticalVisualEffectActivity(borderEnabled: borderEnabled, particlesEnabled: particlesEnabled,
            windowVisible: windowVisible && externallyVisible, sceneActive: scenePhase == .active,
            gameplayBlocked: gameplayBlocked, reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
        content
            .environment(\.tacticalVisualActivity, activity)
            .background(TacticalWindowVisibilityProbe { windowVisible = $0 }
                .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true))
            .onChange(of: activity, initial: true) { _, effective in
                TacticalVisualTrace.record("activity border=\(effective.border) particles=\(effective.particles)")
            }
    }
}

/// Observe only the hosting window, never every window or a global "keyWindow".
/// occlusionState handles moving behind another window or onto another Space;
/// NSApplication hiding and miniaturization are explicit additional gates.
private struct TacticalWindowVisibilityProbe: NSViewRepresentable {
    var changed: (Bool) -> Void

    func makeNSView(context: Context) -> Probe {
        let probe = Probe(frame: .zero)
        probe.changed = changed
        return probe
    }

    func updateNSView(_ nsView: Probe, context: Context) { nsView.changed = changed }

    static func dismantleNSView(_ nsView: Probe, coordinator: Void) {
        nsView.stop()
    }

    final class Probe: NSView {
        var changed: ((Bool) -> Void)?
        private var lastVisible = false
        private var closing = false
        private var updateQueued = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            closing = false
            if let window {
                let center = NotificationCenter.default
                for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                             NSWindow.didDeminiaturizeNotification, NSWindow.didChangeScreenNotification] {
                    center.addObserver(self, selector: #selector(visibilityChanged), name: name, object: window)
                }
                center.addObserver(self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window)
                for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
                    center.addObserver(self, selector: #selector(visibilityChanged), name: name, object: NSApp)
                }
            }
            visibilityChanged()
        }

        @objc private func willClose() {
            closing = true
            visibilityChanged()
        }

        @objc private func visibilityChanged() {
            guard !updateQueued else { return }
            updateQueued = true
            // Coalesce AppKit notifications and avoid changing SwiftUI state
            // synchronously during a representable mount/update.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.updateQueued = false
                let visible = !self.closing && !NSApp.isHidden &&
                    self.window.map { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) } == true
                guard visible != self.lastVisible else { return }
                self.lastVisible = visible
                self.changed?(visible)
            }
        }

        func stop() {
            NotificationCenter.default.removeObserver(self)
            changed = nil
        }
    }
}

private struct TacticalSelectedCardFlow: ViewModifier {
    let isSelected: Bool
    let cornerRadius: CGFloat
    let selectionID: String
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.tacticalVisualActivity) private var activity
    @State private var hovered = false

    func body(content: Content) -> some View {
        let color: Color = theme == .annihilation
            ? Color(red: 1, green: 0.32, blue: 0.12) : Color(red: 1, green: 0.75, blue: 0.21)
        let silhouette = RoundedRectangle(cornerRadius: cornerRadius)
        content.overlay {
            Group {
                if activity.flows(onSelectedCard: isSelected) {
                    TacticalFlowStroke(silhouette: silhouette, color: color)
                        .onAppear { TacticalVisualTrace.record("border mounted id=\(selectionID)") }
                        .onDisappear { TacticalVisualTrace.record("border unmounted id=\(selectionID)") }
                } else if hovered && !isSelected {
                    silhouette.strokeBorder(color.opacity(0.15), lineWidth: 1)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            // Remove the running timeline immediately, even if the caller
            // animates the overall card selection transition.
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        }
        .onHover { hovered = $0 }
    }
}

private struct TacticalFlowStroke: View {
    let silhouette: RoundedRectangle
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let degrees = seconds.truncatingRemainder(dividingBy: 8) * 45
            let gradient = AngularGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .clear, location: 0.75),
                .init(color: color.opacity(0.23), location: 0.80),
                .init(color: color.opacity(0.88), location: 0.87),
                .init(color: color.opacity(0.31), location: 0.92),
                .init(color: .clear, location: 1)
            ], center: .center, angle: .degrees(degrees))
            silhouette.strokeBorder(gradient, lineWidth: 2.5)
                .blur(radius: 2)
                .opacity(0.38)
                .overlay(silhouette.strokeBorder(gradient, lineWidth: 1.2))
        }
    }
}

/// One decorative canvas for the full window, mounted under all page content.
/// It is intentionally outside page/card datum identity and ignores interaction.
struct TacticalParticleBackground: View {
    @Environment(\.tacticalVisualActivity) private var activity
    @Environment(\.interfaceTheme) private var theme

    var body: some View {
        Group {
            if activity.particles {
                TacticalParticleCanvas(theme: theme)
                    .onAppear { TacticalVisualTrace.record("particles mounted") }
                    .onDisappear { TacticalVisualTrace.record("particles unmounted") }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}

private struct TacticalParticleCanvas: View {
    let theme: InterfaceTheme
    @StateObject private var emitter: Emitter

    private final class Emitter: ObservableObject {
        let system: VortexSystem

        init(theme: InterfaceTheme) {
            system = VortexSystem(tags: ["tactical-mote"],
                shape: .box(width: 1, height: 1), birthRate: 1.9,
                lifespan: 11, lifespanVariation: 2, speed: 0.014, speedVariation: 0.007,
                angle: .degrees(28), angleRange: .degrees(40), dampingFactor: 1,
                colors: TacticalParticleCanvas.ramp(for: theme), size: 0.8, sizeVariation: 0.35,
                sizeMultiplierAtDeath: 0.55, startTimeOffset: 8)
        }
    }

    init(theme: InterfaceTheme) {
        self.theme = theme
        // StateObject takes an autoclosure: ordinary window, card or telemetry
        // updates do not even allocate a replacement emitter.
        _emitter = StateObject(wrappedValue: Emitter(theme: theme))
    }

    var body: some View {
        VortexView(emitter.system, targetFrameRate: 20) {
            Circle()
                .fill(.white)
                .frame(width: 3, height: 3)
                .tag("tactical-mote")
        }
        .onChange(of: theme) { _, next in
            // Recolor new particles without replacing the canvas or emitter.
            emitter.system.colors = Self.ramp(for: next)
        }
    }

    private static func ramp(for theme: InterfaceTheme) -> VortexSystem.ColorMode {
        let red = theme == .annihilation
        let green = red ? 0.34 : 0.74
        let blue = red ? 0.15 : 0.29
        return .ramp([1, green, blue, 0], [1, green, blue, 0.30],
                     [1, green, blue, 0.22], [1, green, blue, 0])
    }
}

private enum TacticalVisualTrace {
    static func record(_ event: String) {
        #if DEBUG
        Logger(subsystem: "com.lsjop.hd2fxnative.visual-effects", category: "lifecycle")
            .notice("\(event, privacy: .public)")
        #endif
    }
}
