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
            }
        }
        // The Vortex view receives this actual bounded render size, not a full-pane
        // canvas hidden behind a mask. The geometry is valid at narrow and tall sizes.
        for size in [CGSize(width: 888, height: 755), .init(width: 430, height: 420),
                     .init(width: 1800, height: 1100)] {
            let region = TacticalEffectProfile.particleRegion(in: size)
            assert(region.minX == 0 && region.width == size.width)
            assert(region.minY > 0 && region.maxY < size.height)
            assert(region.height <= 224 && region.height <= size.height * 0.42)
        }
        assert(TacticalEffectProfile.particleRegion(in: .zero) == .zero)
        assert(TacticalEffectProfile.particleRegion(in: CGSize(width: 100, height: 0)) == .zero)
        assert(TacticalEffectProfile.particleFrameRate < 20)
        assert(TacticalEffectProfile.meanParticleCount < 21)
        assert(TacticalEffectProfile.borderDegrees(at: 0) == 0)
        assert(TacticalEffectProfile.borderDegrees(at: TacticalEffectProfile.borderCycle) == 0)
        assert(abs(TacticalEffectProfile.borderDegrees(at: TacticalEffectProfile.borderCycle / 2) - 180) < 0.01)
        print("PASS 64 lifecycle combinations, 192 selection/gate combinations, bounded Vortex region/density and border cycle")
    }
}
