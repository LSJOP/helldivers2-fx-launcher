import AppKit
import OSLog
import QuartzCore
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
    func flows(onLaunchButtonEnabled enabled: Bool) -> Bool { border && enabled }
}

/// Rendering limits are shared by the native decorations and standalone checks.
enum TacticalEffectProfile {
    static let borderCycle: TimeInterval = 8
    static let borderFrameInterval: TimeInterval = 1 / 20.0
    static let launchCycle: TimeInterval = 10
    static let particleFrameRate = 12
    static let headerParticleBirthRate = 2.25
    static let headerParticleSpeed = 0.034
    static let headerParticleSpeedVariation = 0.014
    static let particleLifetime: TimeInterval = 9
    static let meanHeaderParticleCount = headerParticleBirthRate * particleLifetime

    static func borderDegrees(at seconds: TimeInterval) -> Double {
        seconds.truncatingRemainder(dividingBy: borderCycle) * (360 / borderCycle)
    }

    static func launchSweep(at seconds: TimeInterval) -> Double {
        seconds.truncatingRemainder(dividingBy: launchCycle) / launchCycle
    }

    static func headerSpeedScale(for height: CGFloat) -> Double {
        // Vortex integrates normalized coordinates. Use the old 160 pt canvas
        // as the velocity reference so a taller hero does not double px/s.
        160 / Double(max(1, height))
    }

    static func headerRegion(in size: CGSize) -> CGRect {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return .zero }
        return CGRect(origin: .zero, size: size)
    }

    static func sidebarRegion(width: CGFloat, sidebarHeight: CGFloat, artworkHeight: CGFloat) -> CGRect {
        // Reserve the top navigation and brand area even in a short window.
        guard width.isFinite, sidebarHeight.isFinite, artworkHeight.isFinite,
              width > 0, artworkHeight >= 72, sidebarHeight > 394 else { return .zero }
        let height = min(sidebarHeight - 394, artworkHeight + min(118, artworkHeight * 0.65))
        return CGRect(x: 0, y: sidebarHeight - height, width: width, height: height)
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

    /// This button owns its own flow; card selection and hover are not inputs.
    func tacticalLaunchFlow(enabled: Bool, cornerRadius: CGFloat) -> some View {
        modifier(TacticalLaunchFlow(enabled: enabled, cornerRadius: cornerRadius))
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

private struct TacticalLaunchFlow: ViewModifier {
    let enabled: Bool
    let cornerRadius: CGFloat
    @Environment(\.tacticalVisualActivity) private var activity
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.isEnabled) private var environmentEnabled

    func body(content: Content) -> some View {
        content.overlay {
            Group {
                if activity.flows(onLaunchButtonEnabled: enabled && environmentEnabled) {
                    LaunchFlowSweep(cornerRadius: cornerRadius, theme: theme)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear { TacticalVisualTrace.record("launch border mounted") }
                        .onDisappear { TacticalVisualTrace.record("launch border unmounted") }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transaction { $0.animation = nil; $0.disablesAnimations = true }
        }
    }
}

// A fixed outline mask and one moving composited layer. Unlike a SwiftUI
// timeline this does not invalidate the button hierarchy on each animation frame.
private struct LaunchFlowSweep: NSViewRepresentable {
    let cornerRadius: CGFloat
    let theme: InterfaceTheme

    func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateNSView(_ view: Surface, context: Context) {
        let tint = theme == .annihilation
            ? NSColor(srgbRed: 1, green: 0.63, blue: 0.31, alpha: 0.98)
            : NSColor(srgbRed: 1, green: 0.97, blue: 0.63, alpha: 0.98)
        view.configure(radius: cornerRadius, tint: tint)
    }
    static func dismantleNSView(_ view: Surface, coordinator: Void) { view.stop() }

    final class Surface: NSView {
        private let outline = CAShapeLayer()
        private let sweep = CAGradientLayer()
        private let motionKey = "tactical.launch.sweep"
        private var radius: CGFloat = 0
        private var lastSize: CGSize = .zero

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            let backing = CALayer()
            backing.mask = outline
            backing.addSublayer(sweep)
            layer = backing
            outline.fillColor = NSColor.clear.cgColor
            outline.strokeColor = NSColor.white.cgColor
            outline.lineWidth = 1.6
            sweep.startPoint = CGPoint(x: 0, y: 0.5)
            sweep.endPoint = CGPoint(x: 1, y: 0.5)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() } else { needsLayout = true }
        }

        func configure(radius: CGFloat, tint: NSColor) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sweep.colors = [tint.withAlphaComponent(0).cgColor, tint.cgColor, tint.withAlphaComponent(0).cgColor]
            CATransaction.commit()
            if self.radius != radius {
                self.radius = radius
                lastSize = .zero
                needsLayout = true
            }
        }

        override func layout() {
            super.layout()
            guard window != nil, bounds.width > 3, bounds.height > 3,
                  lastSize != bounds.size || sweep.animation(forKey: motionKey) == nil else { return }
            lastSize = bounds.size
            let region = CGRect(origin: .zero, size: lastSize)
            let stroke = region.insetBy(dx: 1.4, dy: 1.4)
            let band = min(110, region.width * 0.23)
            let row = region.midY
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            outline.frame = region
            outline.path = CGPath(roundedRect: stroke, cornerWidth: max(0, radius - 1.4),
                                  cornerHeight: max(0, radius - 1.4), transform: nil)
            sweep.bounds = CGRect(x: 0, y: 0, width: band, height: region.height)
            sweep.position = CGPoint(x: -band / 2, y: row)
            let animation = CABasicAnimation(keyPath: "position.x")
            animation.fromValue = -band / 2
            animation.toValue = region.width + band / 2
            animation.duration = TacticalEffectProfile.launchCycle
            let phase = TacticalEffectProfile.launchSweep(at: Date().timeIntervalSinceReferenceDate)
            animation.beginTime = sweep.convertTime(CACurrentMediaTime(), from: nil) - phase * animation.duration
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            animation.repeatCount = .infinity
            sweep.add(animation, forKey: motionKey)
            CATransaction.commit()
        }

        func stop() { sweep.removeAnimation(forKey: motionKey) }
    }
}

/// The only simulations are the actual header and sidebar render bounds. The
/// placement owner can change geometry without recreating either emitter.
struct TacticalParticleBackground: View {
    enum Region: Equatable { case header, sidebar }
    let region: Region
    let canvasHeight: CGFloat
    @Environment(\.tacticalVisualActivity) private var activity
    @Environment(\.interfaceTheme) private var theme

    var body: some View {
        Group {
            if activity.particles {
                TacticalParticleCanvas(theme: theme, region: region, canvasHeight: canvasHeight)
                    .onAppear { TacticalVisualTrace.record("particles mounted region=\(region)") }
                    .onDisappear { TacticalVisualTrace.record("particles unmounted region=\(region)") }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}

private struct TacticalParticleCanvas: View {
    let theme: InterfaceTheme
    let region: TacticalParticleBackground.Region
    let canvasHeight: CGFloat
    @StateObject private var emitter: Emitter

    init(theme: InterfaceTheme, region: TacticalParticleBackground.Region, canvasHeight: CGFloat) {
        self.theme = theme
        self.region = region
        self.canvasHeight = canvasHeight
        _emitter = StateObject(wrappedValue: Emitter(region: region, canvasHeight: canvasHeight))
    }

    private final class Emitter: ObservableObject {
        let system: VortexSystem

        init(region: TacticalParticleBackground.Region, canvasHeight: CGFloat) {
            if region == .header {
                let scale = TacticalEffectProfile.headerSpeedScale(for: canvasHeight)
                // Let birth locations include the seam under the translucent
                // titlebar and both sides; not a notch around the old header.
                system = VortexSystem(tags: ["tactical-mote", "tactical-mote-dim"],
                    shape: .box(width: 0.98, height: 0.98), birthRate: TacticalEffectProfile.headerParticleBirthRate,
                    lifespan: TacticalEffectProfile.particleLifetime, lifespanVariation: 2.7,
                    speed: TacticalEffectProfile.headerParticleSpeed * scale,
                    speedVariation: TacticalEffectProfile.headerParticleSpeedVariation * scale,
                    angle: .degrees(24), angleRange: .degrees(78), dampingFactor: 1,
                    colors: .ramp([1, 1, 1, 0.30], [1, 1, 1, 0.80], [1, 1, 1, 0.47], [1, 1, 1, 0]),
                    size: 1, sizeVariation: 0.46, sizeMultiplierAtDeath: 0.51, startTimeOffset: 6)
            } else {
                // Vortex uses zero degrees for directly up. Spawn close to the
                // bottom, and let the spatial fade attenuate rising sparks.
                system = VortexSystem(tags: ["tactical-mote", "tactical-mote-dim"], position: SIMD2(0.5, 0.93),
                    shape: .box(width: 0.88, height: 0.11), birthRate: 1.2,
                    lifespan: 8, lifespanVariation: 2,
                    speed: 0.105, speedVariation: 0.033,
                    angle: .degrees(-8), angleRange: .degrees(32), dampingFactor: 0.15,
                    colors: .ramp([1, 1, 1, 0.26], [1, 1, 1, 0.84], [1, 1, 1, 0.50], [1, 1, 1, 0]),
                    size: 1, sizeVariation: 0.53, sizeMultiplierAtDeath: 0.56, startTimeOffset: 5)
            }
        }
    }

    var body: some View {
        // Tint symbols, not the emitter: theme changes retain the particles.
        let tint = theme == .annihilation
            ? Color(red: 1, green: 0.41, blue: 0.24)
            : Color(red: 1, green: 0.80, blue: 0.36)
        let diameter: CGFloat = region == .header ? 4.5 : 3.5
        VortexView(emitter.system, targetFrameRate: TacticalEffectProfile.particleFrameRate) {
            Circle().fill(tint).frame(width: diameter, height: diameter)
                .tag("tactical-mote")
            Circle().fill(tint.opacity(0.64)).frame(width: diameter * 0.83, height: diameter * 0.83)
                .tag("tactical-mote-dim")
        }
        .onChange(of: canvasHeight) { _, height in
            guard region == .header else { return }
            let scale = TacticalEffectProfile.headerSpeedScale(for: height)
            emitter.system.speed = TacticalEffectProfile.headerParticleSpeed * scale
            emitter.system.speedVariation = TacticalEffectProfile.headerParticleSpeedVariation * scale
        }
        .mask {
            if region == .sidebar {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .white.opacity(0.40), location: 0.32),
                    .init(color: .white, location: 0.79),
                    .init(color: .white.opacity(0.82), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.86), location: 0),
                    .init(color: .white, location: 0.12),
                    .init(color: .white, location: 0.88),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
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
