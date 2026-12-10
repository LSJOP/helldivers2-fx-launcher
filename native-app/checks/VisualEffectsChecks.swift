import SwiftUI

// The standalone runner compiles the actual visual-effects implementation
// against Vortex; only the unrelated theme environment has a fixture here.
enum InterfaceTheme: Equatable { case superEarth, annihilation }
extension EnvironmentValues {
    var interfaceTheme: InterfaceTheme { .superEarth }
}

@main struct VisualEffectsChecks {
    static func main() {
        for flags in 0..<64 {
            let border = flags & 1 != 0
            let particles = flags & 2 != 0
            let visible = flags & 4 != 0
            let game = flags & 8 != 0
            let reducedMotion = flags & 16 != 0
            let reducedTransparency = flags & 32 != 0
            let result = TacticalVisualEffectActivity(borderEnabled: border, particlesEnabled: particles,
                windowVisible: visible, gameplayBlocked: game,
                reduceMotion: reducedMotion, reduceTransparency: reducedTransparency)
            assert(result.border == (border && visible && !game && !reducedMotion))
            assert(result.particles == (particles && visible && !game && !reducedMotion && !reducedTransparency))
            for selection: Bool? in [nil, true, false] {
                let memory = result.flows(onSelectedCard: selection == true)
                let network = result.flows(onSelectedCard: selection == false)
                assert(!(memory && network))
                assert((memory || network) == (selection != nil && result.border))
                assert(result.flows(onLaunchButtonEnabled: true) == result.border)
                assert(!result.flows(onLaunchButtonEnabled: false))
            }
        }
        // The regions bound each actual Canvas independently, not as masks
        // on copies of a full-pane simulation.
        for size in [CGSize(width: 888, height: 240), .init(width: 430, height: 178),
                     .init(width: 1800, height: 376)] {
            assert(TacticalEffectProfile.headerRegion(in: size) == CGRect(origin: .zero, size: size))
            assert(abs(TacticalEffectProfile.headerSpeedScale(for: size.height) * Double(size.height) - 160) < 0.01)
            let sidebar = TacticalEffectProfile.sidebarRegion(width: 240, sidebarHeight: size.height + 465,
                                                              artworkHeight: 160)
            assert(sidebar.minY >= 394 && sidebar.maxY == size.height + 465)
            assert(sidebar.height > 160 && sidebar.height <= 278)
        }
        assert(TacticalEffectProfile.headerRegion(in: .zero) == .zero)
        assert(TacticalEffectProfile.headerRegion(in: CGSize(width: 100, height: 0)) == .zero)
        assert(TacticalEffectProfile.sidebarRegion(width: 64, sidebarHeight: 900, artworkHeight: 53) == .zero)
        assert(TacticalEffectProfile.sidebarRegion(width: 240, sidebarHeight: 350, artworkHeight: 85) == .zero)
        assert(TacticalEffectProfile.particleFrameRate == 16)
        assert(TacticalEffectProfile.headerParticleBirthRate == 1.5 * 1.5)
        assert(TacticalEffectProfile.headerParticleSpeed / 0.024 >= 1.30 &&
               TacticalEffectProfile.headerParticleSpeed / 0.024 <= 1.50)
        assert(TacticalEffectProfile.meanHeaderParticleCount < 21)
        assert(TacticalEffectProfile.launchCycle > TacticalEffectProfile.borderCycle)
        assert(TacticalEffectProfile.launchSweep(at: 0) == TacticalEffectProfile.launchSweep(at: TacticalEffectProfile.launchCycle))
        assert(TacticalEffectProfile.launchSweep(at: TacticalEffectProfile.launchCycle / 2) == 0.5)
        assert(TacticalEffectProfile.borderDegrees(at: 0) == 0)
        assert(TacticalEffectProfile.borderDegrees(at: TacticalEffectProfile.borderCycle) == 0)
        assert(abs(TacticalEffectProfile.borderDegrees(at: TacticalEffectProfile.borderCycle / 2) - 180) < 0.01)
        var tuning = TacticalVisualEffectTuning.defaults
        assert(TacticalVisualEffectTuning.Control.allCases.count == 5)
        for control in TacticalVisualEffectTuning.Control.allCases {
            assert(tuning[control] == 1)
            tuning.set(control, to: -100)
            assert(tuning[control] == control.range.lowerBound)
            tuning.set(control, to: 100)
            assert(tuning[control] == control.range.upperBound)
            tuning.set(control, to: .nan)
            assert(tuning[control] == 1)
            tuning.set(control, to: 1.25)
        }
        assert(TacticalVisualEffectTuning(saved: tuning.preferences) == tuning)
        assert(TacticalVisualEffectTuning(saved: ["particleSize": "invalid", "particleDensity": Double.infinity]) == .defaults)
        assert(TacticalEffectProfile.particleBirthRate(header: true, tuning: .defaults) == 2.25)
        assert(TacticalEffectProfile.particleBirthRate(header: false, tuning: .defaults) == 1.2)
        tuning.set(.particleDensity, to: 100)
        assert(TacticalEffectProfile.particleBirthRate(header: true, tuning: tuning) *
            (TacticalEffectProfile.particleLifetime + TacticalEffectProfile.headerLifetimeVariation)
            < Double(TacticalEffectProfile.headerParticleBudget))
        assert(TacticalEffectProfile.particleBirthRate(header: false, tuning: tuning) *
            (TacticalEffectProfile.sidebarParticleLifetime + TacticalEffectProfile.sidebarLifetimeVariation)
            < Double(TacticalEffectProfile.sidebarParticleBudget))
        print("PASS visual effect defaults, range clamps, persistence round-trip and emitter budgets")
        print("PASS 64 lifecycle combinations, 192 selection/gate combinations, bounded Vortex region/density and border cycle")
    }
}
