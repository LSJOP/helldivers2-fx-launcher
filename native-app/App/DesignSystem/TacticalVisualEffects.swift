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

/// Multipliers preserve the established v1.6.1 appearance at 100%.
struct TacticalVisualEffectTuning: Equatable {
    enum Control: String, CaseIterable, Identifiable {
        case borderBrightness, borderSpeed, particleDensity, particleSpeed, particleSize

        var id: String { rawValue }
        var range: ClosedRange<Double> {
            switch self {
            case .borderBrightness: return 0.25...1.5
            case .borderSpeed, .particleSpeed: return 0.5...1.75
            case .particleDensity, .particleSize: return 0.5...1.5
            }
        }
    }

    static let defaults = Self()
    static let preferenceKey = "NativeVisualEffectTuning"
    private var values: [Control: Double] = [:]

    init(saved: [String: Any] = [:]) {
        for control in Control.allCases {
            if let number = saved[control.rawValue] as? Double {
                set(control, to: number)
            }
        }
    }

    subscript(control: Control) -> Double { values[control] ?? 1 }
    var preferences: [String: Double] {
        Dictionary(uniqueKeysWithValues: Control.allCases.map { ($0.rawValue, self[$0]) })
    }

    mutating func set(_ control: Control, to value: Double) {
        let range = control.range
        let clamped = value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : 1
        if abs(clamped - 1) < 0.001 { values.removeValue(forKey: control) }
        else { values[control] = clamped }
    }
}

/// Rendering limits are shared by the native decorations and standalone checks.
enum TacticalEffectProfile {
    static let borderCycle: TimeInterval = 8
    static let borderFrameInterval: TimeInterval = 1 / 20.0
    static let launchCycle: TimeInterval = 10
    static let launchFrameInterval: TimeInterval = 1 / 16.0
    static let particleFrameRate = 16
    static let headerParticleBirthRate = 2.25
    static let sidebarParticleBirthRate = 1.2
    static let sidebarParticleSpeed = 0.105
    static let sidebarParticleSpeedVariation = 0.033
    static let headerLifetimeVariation = 2.7
    static let sidebarParticleLifetime: TimeInterval = 8
    static let sidebarLifetimeVariation = 2.0
    // Pinned Vortex exposes a lifetime emission limit, not a live-count API.
    // Bound birth rate × maximum lifespan, with margin for a normal update.
    static let headerParticleBudget = 40
    static let sidebarParticleBudget = 20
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

    static func particleBirthRate(header: Bool, tuning: TacticalVisualEffectTuning) -> Double {
        let base = header ? headerParticleBirthRate : sidebarParticleBirthRate
        let longestLife = header ? particleLifetime + headerLifetimeVariation
            : sidebarParticleLifetime + sidebarLifetimeVariation
        let budget = header ? headerParticleBudget : sidebarParticleBudget
        return min(base * tuning[.particleDensity], Double(budget - 1) / longestLife)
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

private struct TacticalVisualTuningKey: EnvironmentKey {
    static let defaultValue = TacticalVisualEffectTuning.defaults
}

private extension EnvironmentValues {
    var tacticalVisualTuning: TacticalVisualEffectTuning {
        get { self[TacticalVisualTuningKey.self] }
        set { self[TacticalVisualTuningKey.self] = newValue }
    }

    var tacticalVisualActivity: TacticalVisualEffectActivity {
        get { self[TacticalVisualEffectKey.self] }
        set { self[TacticalVisualEffectKey.self] = newValue }
    }
}

extension View {
    /// Install once at the window root. Includes decorations already applied to content.
    func tacticalVisualEffects(borderEnabled: Bool, particlesEnabled: Bool, gameplayBlocked: Bool,
                               windowVisible: Bool = true, tuning: TacticalVisualEffectTuning = .defaults) -> some View {
        modifier(TacticalVisualEffectLifecycle(borderEnabled: borderEnabled, particlesEnabled: particlesEnabled,
                                               gameplayBlocked: gameplayBlocked, externallyVisible: windowVisible))
            .environment(\.tacticalVisualTuning, tuning)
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
                    TacticalCompositedFlow(kind: .card, cornerRadius: cornerRadius, theme: theme)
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
                    TacticalCompositedFlow(kind: .launch, cornerRadius: cornerRadius, theme: theme)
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

/// A single deadline clock for the small mounted native decorations. No
/// SwiftUI state changes are driven by frames. An empty clock has no timer.
@MainActor private final class TacticalDecorationClock {
    static let shared = TacticalDecorationClock()
    private struct Item {
        weak var view: NSView?
        var interval: TimeInterval
        var due: TimeInterval
        var render: (TimeInterval) -> Void
    }
    private var items: [ObjectIdentifier: Item] = [:]
    private var timer: DispatchSourceTimer?

    func attach(_ view: NSView, interval: TimeInterval, render: @escaping (TimeInterval) -> Void) {
        let id = ObjectIdentifier(view)
        guard items[id] == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        items[id] = Item(view: view, interval: interval, due: now + interval, render: render)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        render(now)
        CATransaction.commit()
        arm()
    }

    func detach(_ view: NSView) {
        items.removeValue(forKey: ObjectIdentifier(view))
        arm()
    }

    private func arm() {
        guard let next = items.values.lazy.map(\.due).min() else {
            timer?.cancel()
            timer = nil
            return
        }
        let source: DispatchSourceTimer
        if let timer {
            source = timer
        } else {
            source = DispatchSource.makeTimerSource(queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer = source
            source.activate()
        }
        let now = ProcessInfo.processInfo.systemUptime
        source.schedule(deadline: .now() + max(0.001, next - now), leeway: .milliseconds(1))
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for id in Array(items.keys) {
            guard var item = items[id] else { continue }
            guard item.view != nil else { items.removeValue(forKey: id); continue }
            guard item.due - now <= 0.001 else { continue }
            // Skip obsolete deadlines, never catch up by drawing extra frames.
            item.due += item.interval * max(1, floor((now - item.due) / item.interval) + 1)
            items[id] = item
            item.render(now)
        }
        CATransaction.commit()
        arm()
    }
}

/// Static outline mask plus two small compositing operations: rotating a
/// conic stop pattern or translating a narrow launch gradient. The host view
/// does not redraw SwiftUI layout or turn a gradient into a new image per tick.
private struct TacticalCompositedFlow: NSViewRepresentable {
    enum Kind: Equatable { case card, launch }
    let kind: Kind
    let cornerRadius: CGFloat
    let theme: InterfaceTheme
    @Environment(\.tacticalVisualTuning) private var tuning

    func makeNSView(context: Context) -> Surface {
        let surface = Surface(kind: kind)
        surface.configure(radius: cornerRadius, theme: theme, tuning: tuning)
        return surface
    }

    func updateNSView(_ surface: Surface, context: Context) { surface.configure(radius: cornerRadius, theme: theme, tuning: tuning) }

    static func dismantleNSView(_ surface: Surface, coordinator: Void) {
        TacticalDecorationClock.shared.detach(surface)
    }

    final class Surface: NSView {
        private let kind: Kind
        private let gradient = CAGradientLayer()
        private let outline = CAShapeLayer()
        private var radius: CGFloat = 0
        private var theme: InterfaceTheme?
        private var brightness = 1.0
        private var speed = 1.0
        private var timeAnchor: TimeInterval = 0
        private var phaseAnchor: TimeInterval = 0
        private var sized: CGSize = .zero

        init(kind: Kind) {
            self.kind = kind
            super.init(frame: .zero)
            wantsLayer = true
            let backing = CALayer()
            backing.mask = outline
            backing.addSublayer(gradient)
            layer = backing
            outline.fillColor = nil
            outline.strokeColor = NSColor.white.cgColor
            gradient.type = kind == .card ? .conic : .axial
            gradient.startPoint = kind == .card ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }

        func configure(radius: CGFloat, theme: InterfaceTheme, tuning: TacticalVisualEffectTuning) {
            let now = ProcessInfo.processInfo.systemUptime
            #if DEBUG
            if NativeLocalization.isolatedBetaUITuningPersistence,
               brightness != tuning[.borderBrightness] || speed != tuning[.borderSpeed] {
                TacticalVisualTrace.record("review border brightness=\(tuning[.borderBrightness]) speed=\(tuning[.borderSpeed])")
            }
            #endif
            if speed != tuning[.borderSpeed] {
                // Keep the current phase continuous when dragging the speed slider.
                phaseAnchor = phaseTime(at: now)
                timeAnchor = now
                speed = tuning[.borderSpeed]
            }
            let changedRadius = self.radius != radius
            self.radius = radius
            if self.theme != theme || brightness != tuning[.borderBrightness] {
                self.theme = theme
                brightness = tuning[.borderBrightness]
                let tint: NSColor
                switch kind {
                case .card:
                    tint = theme == .annihilation ? .init(srgbRed: 1, green: 0.32, blue: 0.12, alpha: 1)
                        : .init(srgbRed: 1, green: 0.75, blue: 0.21, alpha: 1)
                case .launch:
                    tint = theme == .annihilation ? .init(srgbRed: 1, green: 0.63, blue: 0.31, alpha: 1)
                        : .init(srgbRed: 1, green: 0.97, blue: 0.63, alpha: 1)
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if kind == .card {
                    gradient.locations = [0, 0.57, 0.68, 0.78, 0.86, 0.90, 1]
                    gradient.colors = [0, 0, 0.16, 0.54, 0.96, 0.54, 0].map { tint.withAlphaComponent(min(1, $0 * brightness)).cgColor }
                } else {
                    gradient.locations = [0, 0.5, 1]
                    gradient.colors = [0, 0.98, 0].map { tint.withAlphaComponent(min(1, $0 * brightness)).cgColor }
                }
                CATransaction.commit()
            }
            if changedRadius { sized = .zero; needsLayout = true }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                TacticalDecorationClock.shared.detach(self)
            } else {
                TacticalDecorationClock.shared.attach(self,
                    interval: kind == .card ? TacticalEffectProfile.borderFrameInterval : TacticalEffectProfile.launchFrameInterval
                ) { [weak self] now in self?.render(now) }
            }
        }

        override func layout() {
            super.layout()
            let size = bounds.size
            guard size != sized, size.width > 0, size.height > 0 else { return }
            sized = size
            let width: CGFloat = kind == .card ? 1.8 : 1.6
            let inset = (kind == .card ? 1.8 : 0.6) + width / 2
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            outline.frame = CGRect(origin: .zero, size: size)
            outline.lineWidth = width
            outline.path = rect.width > 0 && rect.height > 0
                ? CGPath(roundedRect: rect, cornerWidth: max(0, radius - inset),
                         cornerHeight: max(0, radius - inset), transform: nil) : nil
            if kind == .card {
                let side = hypot(size.width, size.height)
                gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                gradient.position = CGPoint(x: size.width / 2, y: size.height / 2)
            } else {
                gradient.bounds = CGRect(x: 0, y: 0, width: min(110, size.width * 0.23), height: size.height)
                gradient.position.y = size.height / 2
            }
            render(ProcessInfo.processInfo.systemUptime)
            CATransaction.commit()
        }

        private func phaseTime(at now: TimeInterval) -> TimeInterval {
            phaseAnchor + (now - timeAnchor) * speed
        }

        private func render(_ now: TimeInterval) {
            guard sized.width > 0 else { return }
            let seconds = phaseTime(at: now)
            if kind == .card {
                let angle = TacticalEffectProfile.borderDegrees(at: seconds) * .pi / 180
                gradient.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            } else {
                let band = gradient.bounds.width
                gradient.position.x = (sized.width + band) * TacticalEffectProfile.launchSweep(at: seconds) - band / 2
            }
        }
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
    @Environment(\.tacticalVisualTuning) private var tuning

    // Vortex speed and birth rate apply only to newly spawned particles.
    // Restart its existing warm-start emitter only for those two discrete changes;
    // size/tint changes rerender symbols without replacing the simulation.
    private struct EmitterKey: Hashable { let speed: Double; let density: Double }

    var body: some View {
        Group {
            if activity.particles {
                TacticalParticleCanvas(theme: theme, region: region, canvasHeight: canvasHeight, tuning: tuning)
                    .id(EmitterKey(speed: tuning[.particleSpeed], density: tuning[.particleDensity]))
                    .onAppear { TacticalVisualTrace.record("particles mounted region=\(region)") }
                    #if DEBUG
                    .onChange(of: tuning, initial: true) { _, value in
                        if NativeLocalization.isolatedBetaUITuningPersistence {
                            TacticalVisualTrace.record("review particles region=\(region) density=\(value[.particleDensity]) speed=\(value[.particleSpeed]) size=\(value[.particleSize])")
                        }
                    }
                    #endif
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
    let tuning: TacticalVisualEffectTuning
    @StateObject private var emitter: Emitter

    init(theme: InterfaceTheme, region: TacticalParticleBackground.Region, canvasHeight: CGFloat,
         tuning: TacticalVisualEffectTuning) {
        self.theme = theme
        self.region = region
        self.canvasHeight = canvasHeight
        self.tuning = tuning
        _emitter = StateObject(wrappedValue: Emitter(region: region, canvasHeight: canvasHeight, tuning: tuning))
    }

    private final class Emitter: ObservableObject {
        let system: VortexSystem

        init(region: TacticalParticleBackground.Region, canvasHeight: CGFloat, tuning: TacticalVisualEffectTuning) {
            let speed = tuning[.particleSpeed]
            let birthRate = TacticalEffectProfile.particleBirthRate(header: region == .header, tuning: tuning)
            if region == .header {
                let scale = TacticalEffectProfile.headerSpeedScale(for: canvasHeight)
                // Let birth locations include the seam under the translucent
                // titlebar and both sides; not a notch around the old header.
                system = VortexSystem(tags: ["tactical-mote", "tactical-mote-dim"],
                    shape: .box(width: 0.98, height: 0.98), birthRate: birthRate,
                    lifespan: TacticalEffectProfile.particleLifetime, lifespanVariation: TacticalEffectProfile.headerLifetimeVariation,
                    speed: TacticalEffectProfile.headerParticleSpeed * scale * speed,
                    speedVariation: TacticalEffectProfile.headerParticleSpeedVariation * scale * speed,
                    angle: .degrees(24), angleRange: .degrees(78), dampingFactor: 1,
                    colors: .ramp([1, 1, 1, 0.30], [1, 1, 1, 0.80], [1, 1, 1, 0.47], [1, 1, 1, 0]),
                    size: 1, sizeVariation: 0.46, sizeMultiplierAtDeath: 0.51, startTimeOffset: 6)
            } else {
                // Vortex uses zero degrees for directly up. Spawn close to the
                // bottom, and let the spatial fade attenuate rising sparks.
                system = VortexSystem(tags: ["tactical-mote", "tactical-mote-dim"], position: SIMD2(0.5, 0.93),
                    shape: .box(width: 0.88, height: 0.11), birthRate: birthRate,
                    lifespan: TacticalEffectProfile.sidebarParticleLifetime,
                    lifespanVariation: TacticalEffectProfile.sidebarLifetimeVariation,
                    speed: TacticalEffectProfile.sidebarParticleSpeed * speed,
                    speedVariation: TacticalEffectProfile.sidebarParticleSpeedVariation * speed,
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
        let diameter: CGFloat = (region == .header ? 4.5 : 3.5) * CGFloat(tuning[.particleSize])
        VortexView(emitter.system, targetFrameRate: TacticalEffectProfile.particleFrameRate) {
            Circle().fill(tint).frame(width: diameter, height: diameter)
                .tag("tactical-mote")
            Circle().fill(tint.opacity(0.64)).frame(width: diameter * 0.83, height: diameter * 0.83)
                .tag("tactical-mote-dim")
        }
        .onChange(of: canvasHeight) { _, height in
            guard region == .header else { return }
            let scale = TacticalEffectProfile.headerSpeedScale(for: height)
            emitter.system.speed = TacticalEffectProfile.headerParticleSpeed * scale * tuning[.particleSpeed]
            emitter.system.speedVariation = TacticalEffectProfile.headerParticleSpeedVariation * scale * tuning[.particleSpeed]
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
