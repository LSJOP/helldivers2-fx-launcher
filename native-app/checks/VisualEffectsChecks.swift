import SwiftUI

// The standalone runner compiles the actual visual-effects implementation
// against Vortex; only the unrelated theme environment has a fixture here.
enum InterfaceTheme: Equatable { case superEarth, annihilation }
extension EnvironmentValues {
    var interfaceTheme: InterfaceTheme { .superEarth }
}

@main struct VisualEffectsChecks {
    static func main() {
        for flags in 0..<128 {
            let border = flags & 1 != 0
            let particles = flags & 2 != 0
            let visible = flags & 4 != 0
            let active = flags & 8 != 0
            let game = flags & 16 != 0
            let reducedMotion = flags & 32 != 0
            let reducedTransparency = flags & 64 != 0
            let result = TacticalVisualEffectActivity(borderEnabled: border, particlesEnabled: particles,
                windowVisible: visible, sceneActive: active, gameplayBlocked: game,
                reduceMotion: reducedMotion, reduceTransparency: reducedTransparency)
            assert(result.border == (border && visible && active && !game && !reducedMotion))
            assert(result.particles == (particles && visible && active && !game && !reducedMotion && !reducedTransparency))
            for selection: Bool? in [nil, true, false] {
                let memory = result.flows(onSelectedCard: selection == true)
                let network = result.flows(onSelectedCard: selection == false)
                assert(!(memory && network))
                assert((memory || network) == (selection != nil && result.border))
            }
        }
        print("PASS 128 lifecycle combinations and 384 card selection/gate combinations")
    }
}
