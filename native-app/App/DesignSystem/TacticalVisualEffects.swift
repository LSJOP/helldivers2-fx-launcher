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
         gameplayBlocked: Bool = false,
         reduceMotion: Bool = false, reduceTransparency: Bool = false) {
        let eligible = windowVisible && !gameplayBlocked && !reduceMotion
        border = eligible && borderEnabled
        particles = eligible && particlesEnabled && !reduceTransparency
    }

    func flows(onSelectedCard selected: Bool) -> Bool { border && selected }
}

/// Rendering limits are shared by the native decorations and standalone checks.
enum TacticalEffectProfile {
    static let borderCycle: TimeInterval = 8
    static let borderFrameInterval: TimeInterval = 1 / 20.0
    static let particleFrameRate = 16
    static let particleBirthRate = 1.65
    static let particleLifetime: TimeInterval = 9
    static let meanParticleCount = particleBirthRate * particleLifetime

    static func borderDegrees(at seconds: TimeInterval) -> Double {
        seconds.truncatingRemainder(dividingBy: borderCycle) * (360 / borderCycle)
    }

    static func particleRegion(in size: CGSize) -> CGRect {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return .zero }
        // Cover the lower header and first operational cards. SwiftUI proposes
        // this size to Vortex's actual Canvas, not to a full-pane masked canvas.
        return CGRect(x: 0, y: min(168, size.height * 0.25), width: size.width,
                      height: min(224, size.height * 0.42))
    }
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
    @State private var windowVisible = false

    func body(content: Content) -> some View {
        // A visible Mac window can be non-key (for example while using another
        // window on the same display). Actual window visibility, not focus, gates rendering.
        let activity = TacticalVisualEffectActivity(borderEnabled: borderEnabled, particlesEnabled: particlesEnabled,
            windowVisible: windowVisible && externallyVisible,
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
        TimelineView(.animation(minimumInterval: TacticalEffectProfile.borderFrameInterval)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let degrees = TacticalEffectProfile.borderDegrees(at: seconds)
            let gradient = AngularGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .clear, location: 0.57),
                .init(color: color.opacity(0.16), location: 0.68),
                .init(color: color.opacity(0.54), location: 0.78),
                .init(color: color.opacity(0.96), location: 0.86),
                .init(color: color.opacity(0.54), location: 0.90),
                .init(color: .clear, location: 1)
            ], center: .center, angle: .degrees(degrees))
            // Separate the moving highlight from the permanent 1.5 pt outline.
            // The tapered gradient is the glow; no blur or second draw pass.
            silhouette.inset(by: 1.8).strokeBorder(gradient, lineWidth: 1.8)
        }
    }
}

/// One bounded decorative canvas owned by the detail pane, not the page.
struct TacticalParticleBackground: View {
    @Environment(\.tacticalVisualActivity) private var activity
    @Environment(\.interfaceTheme) private var theme

    var body: some View {
        Group {
            if activity.particles {
                GeometryReader { proxy in
                    let region = TacticalEffectProfile.particleRegion(in: proxy.size)
                    if !region.isEmpty {
                        TacticalParticleCanvas(theme: theme)
                            .frame(width: region.width, height: region.height)
                            .clipped()
                            .position(x: region.midX, y: region.midY)
                            .onAppear { TacticalVisualTrace.record("particles mounted") }
                            .onDisappear { TacticalVisualTrace.record("particles unmounted") }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}

private struct TacticalParticleCanvas: View {
    let theme: InterfaceTheme
    @StateObject private var emitter = Emitter()

    private final class Emitter: ObservableObject {
        // Vortex 1.0.6 passes alpha to both its colorMultiply filter and its
        // draw context. Start with a visible low-alpha band, grow briefly,
        // then fade softly; the surrounding tactical glass attenuates it again.
        let system = VortexSystem(tags: ["tactical-mote"],
            shape: .box(width: 0.93, height: 0.74), birthRate: TacticalEffectProfile.particleBirthRate,
            lifespan: TacticalEffectProfile.particleLifetime, lifespanVariation: 2,
            speed: 0.024, speedVariation: 0.009,
            angle: .degrees(28), angleRange: .degrees(46), dampingFactor: 1,
            colors: .ramp([1, 1, 1, 0.40], [1, 1, 1, 0.73], [1, 1, 1, 0.55], [1, 1, 1, 0]),
            size: 1, sizeVariation: 0.26, sizeMultiplierAtDeath: 0.62, startTimeOffset: 6)
    }

    var body: some View {
        // Tint the symbols rather than the emitter, so existing particles
        // recolor immediately without recreating the system on a theme change.
        let tint = theme == .annihilation
            ? Color(red: 1, green: 0.41, blue: 0.24)
            : Color(red: 1, green: 0.80, blue: 0.36)
        VortexView(emitter.system, targetFrameRate: TacticalEffectProfile.particleFrameRate) {
            Circle()
                .fill(tint)
                .frame(width: 4.5, height: 4.5)
                .tag("tactical-mote")
        }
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
