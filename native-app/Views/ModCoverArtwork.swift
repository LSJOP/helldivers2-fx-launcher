import SwiftUI

extension ModFunction {
    /// Constant sRGB signal colors. Only controls outside the illustration
    /// inherit the active Launcher theme.
    private var rgb: UInt32 {
        switch self {
        case .network: 0x42C9B0
        case .time: 0x72B9EE
        case .hud: 0xE9AD58
        case .weapon: 0xD6B84C
        case .armor: 0xA38BD8
        case .character: 0xC39AD8
        case .audio: 0xDB849F
        case .visual: 0x58BBD5
        case .framework: 0xA5ADBA
        case .data: 0x6495D8
        case .utility: 0x81BE98
        case .other: 0x8095AF
        }
    }
    var tint: Color {
        Color(
            .sRGB, red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}

/// Static artwork for missing covers. No timeline, system theme dependency,
/// random state, asset downloads or telemetry. Old directory symbols remain
/// available on unclassified cards.
struct ModIconCover: View, Equatable {
    let id: String
    let function: ModFunction
    let tokenName: String?

    var body: some View {
        let tint = function.tint
        let seed = ModFunction.variant(id)
        Canvas(opaque: true) { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let center = CGPoint(x: size.width * (size.height > 170 ? 0.5 : 0.74), y: size.height / 2)
            let scale = min(size.height / 86, size.width / 275)
            let bounds = Path(CGRect(origin: .zero, size: size))
            context.fill(bounds, with: .color(Color(.sRGB, red: 0.038, green: 0.052, blue: 0.076)))
            context.fill(
                bounds,
                with: .linearGradient(
                    Gradient(colors: [
                        tint.opacity(0.055), tint.opacity(0.16),
                        tint.opacity(0.10)
                    ]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            context.fill(
                bounds,
                with: .radialGradient(
                    Gradient(colors: [tint.opacity(0.26), tint.opacity(0)]),
                    center: center, startRadius: 0, endRadius: 124 * scale))
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: scale, y: scale)
            let plate = CoverPlate(context: context, tint: tint, seed: seed)
            plate.draw(function, id: id, width: size.width / scale)
        } symbols: {
            if function == .other, let tokenName, tokenName != "shippingbox", !tokenName.contains("/") {
                Image(systemName: tokenName).font(.system(size: 26, weight: .medium)).foregroundStyle(tint).tag(1)
            }
        }
        .clipped().accessibilityHidden(true)
    }
}

private struct CoverPlate {
    let context: GraphicsContext
    let tint: Color
    let seed: UInt32
    private let ink = Color(.sRGB, red: 0.04, green: 0.065, blue: 0.09)
    private var alternate: Bool { seed & 1 != 0 }
    private var variant: UInt32 { (seed >> 4) % 3 }
    private var pattern: UInt32 { (seed >> 8) % 3 }
    private typealias Vertex = (CGFloat, CGFloat)

    func draw(_ kind: ModFunction, id: String, width: CGFloat) {
        texture(kind, width: width)
        switch kind {
        case .network: radar(width: width)
        case .time: timer()
        case .hud:
            if id == "supplies" || (id != "session" && variant == 1) { supplies() }
            else if variant == 0 { commandDisplay() }
            else { sights(optics: false) }
        case .weapon:
            if pattern == 1 { equipmentProfile() }
            else if variant == 0 { magazine() }
            else { sights(optics: true) }
        case .armor:
            if pattern == 1 { plateCarrier() } else { armor() }
        case .character:
            if pattern == 0 { sideScan() } else { visor() }
        case .audio: spectrum(width: width)
        case .visual: orbit()
        case .framework:
            if id == "hudkit" || (id != "mdl3" && alternate) { layers() } else { processor() }
        case .data: matrix()
        case .utility: gear()
        case .other:
            if let symbol = context.resolveSymbol(id: 1) {
                cornerMarks(32, 26)
                context.draw(symbol, at: .zero)
            } else {
                layers()
            }
        }
    }

    private func stroke(_ path: Path, _ opacity: Double, _ width: CGFloat = 1) {
        context.stroke(path, with: .color(tint.opacity(opacity)), lineWidth: width)
    }
    private func trace(_ vertices: [Vertex], _ opacity: Double, _ width: CGFloat = 1, fill: Double? = nil) {
        guard let first = vertices.first else { return }
        var line = Path()
        line.move(to: .init(x: first.0, y: first.1))
        for (x, y) in vertices.dropFirst() { line.addLine(to: .init(x: x, y: y)) }
        if let fill {
            line.closeSubpath()
            context.fill(line, with: .color(ink.opacity(0.8)))
            context.fill(line, with: .color(tint.opacity(fill)))
        }
        stroke(line, opacity, width)
    }
    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ opacity: Double) {
        context.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(tint.opacity(opacity)))
    }
    private func ring(_ radius: CGFloat, _ opacity: Double, _ width: CGFloat = 1, center: Vertex = (0, 0)) {
        stroke(
            Path(
                ellipseIn: CGRect(
                    x: center.0 - radius, y: center.1 - radius,
                    width: radius * 2, height: radius * 2)), opacity, width)
    }
    private func node(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 2) {
        let point = CGPoint(x: x, y: y)
        let halo = Path(ellipseIn: CGRect(x: x - r * 4, y: y - r * 4, width: r * 8, height: r * 8))
        context.fill(
            halo,
            with: .radialGradient(
                Gradient(colors: [tint.opacity(0.8), tint.opacity(0)]),
                center: point, startRadius: 0, endRadius: r * 4))
        context.fill(
            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
            with: .color(.white.opacity(0.92)))
    }
    private func polar(_ a: CGFloat, _ r: CGFloat) -> Vertex { (cos(a) * r, sin(a) * r) }
    private func arc(_ r: CGFloat, _ start: Double, _ end: Double, _ opacity: Double, _ width: CGFloat) {
        var path = Path()
        path.addArc(center: .zero, radius: r, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
        stroke(path, opacity, width)
    }
    private func cornerMarks(_ x: CGFloat, _ y: CGFloat) {
        for sx: CGFloat in [-1, 1] {
            for sy: CGFloat in [-1, 1] {
                trace([(sx * (x - 10), sy * y), (sx * x, sy * y), (sx * x, sy * (y - 8))], 0.85, 1.6)
            }
        }
    }

    private func texture(_ kind: ModFunction, width: CGFloat) {
        let step: CGFloat = alternate ? 14 : 18
        var grid = Path()
        switch kind {
        case .time, .network, .data, .hud, .other:
            for x in stride(from: -width, through: width / 2, by: step) {
                grid.move(to: .init(x: x, y: -60))
                grid.addLine(to: .init(x: x, y: 60))
            }
            for y in stride(from: -54, through: 54, by: step) {
                grid.move(to: .init(x: -width, y: y))
                grid.addLine(to: .init(x: width / 2, y: y))
            }
        case .visual, .character, .audio:
            for y in stride(from: -45, through: 45, by: 4.0) {
                grid.move(to: .init(x: -width, y: y))
                grid.addLine(to: .init(x: width / 2, y: y))
            }
        default:
            for x in stride(from: -width, through: width / 2, by: 9.0) {
                grid.move(to: .init(x: x - 30, y: 52))
                grid.addLine(to: .init(x: x + 30, y: -52))
            }
        }
        stroke(grid, 0.13, 0.55)
        for side: CGFloat in [-1, 1] {
            let y = side * 34
            trace([(-width, y), (-102, y), (-94, y - side * 8), (-67, y - side * 8)], 0.28, 0.7)
            for i in 0..<5 {
                let x = -103 - CGFloat(i) * 6
                trace([(x, y - side * 2), (x - 3, y + side * 2)], i < 2 ? 0.8 : 0.38, 2)
            }
            trace([(68, y), (84, y), (92, y - side * 8), (width / 2, y - side * 8)], 0.27, 0.8)
        }
    }

    private func radar(width: CGFloat) {
        let side: CGFloat = alternate ? 1 : -1
        var wave = Path()
        wave.move(to: CGPoint(x: -width, y: 0))
        for x in stride(from: -width, through: -42, by: 1.5) {
            let amplitude = 3 + 17 * pow(cos((x + 4) * 0.044), 8)
            wave.addLine(to: .init(x: x, y: amplitude * sin(x * 0.45)))
        }
        stroke(wave, 0.7, 1.25)
        for r: CGFloat in [10, 20, 30, 40, 56] { ring(r, r == 30 ? 0.8 : 0.34, r == 30 ? 1.5 : 0.8) }
        trace([(-44, 0), (98, 0)], 0.5, 0.8)
        trace([(0, -48), (0, 48)], 0.5, 0.8)
        for i in 0..<24 {
            let angle = CGFloat(i) * .pi / 12
            trace([polar(angle, 33), polar(angle, i.isMultiple(of: 3) ? 39 : 35)], 0.6)
        }
        let sweep: CGFloat = side > 0 ? -0.72 : -2.42
        for i in 0..<32 {
            let angle = sweep + side * CGFloat(i) * 0.033
            trace(
                [(0, 0), polar(angle, 30), polar(angle + side * 0.033, 30)], 0.045, 0.3,
                fill: 0.62 - Double(i) * 0.017)
        }
        trace([(0, 0), polar(sweep, 34)], 1, 1.7)
        node(17 * side, -15, 2.4)
        node(-14 * side, -7, 1.8)
        node(7 * side, 15, 1.4)
        node(0, 0, 2)
        for i in 0..<5 { box(64 + CGFloat(i) * 5, 12 - CGFloat(i) * 4, 3, CGFloat(i) * 4 + 3, 0.78 - Double(i) * 0.1) }
    }

    private func timer() {
        for tick in 0..<60 {
            let a = CGFloat(tick) * CGFloat.pi / 30
            let major = tick.isMultiple(of: 5)
            trace([polar(a, major ? 31 : 35), polar(a, 38)], major ? 0.98 : 0.52, major ? 2 : 0.8)
        }
        ring(26, 0.8, 1.4)
        ring(17, 0.32, 0.8)
        arc(42, -135, alternate ? 14 : 32, 0.9, 2.5)
        arc(42, 43, 218, 0.27, 2)
        for i in 0..<6 {
            let begin = Double(i) * 10 - 30
            arc(60, begin, begin + 7, i < 4 ? 0.52 : 0.19, 4)
        }
        for side: CGFloat in [-1, 1] {
            for i in 0..<14 {
                let x = side * (52 + CGFloat(i) * 5)
                let h: CGFloat = i.isMultiple(of: 5) ? 8 : 3
                trace([(x, -h), (x, h)], 0.42, 0.9)
            }
        }
        let hand = polar(alternate ? -0.6 : -1.17, 19)
        trace([(-12, -9), (0, 0), hand], 1, 2.8)
        trace([(-3, -6), (9, 18)], 0.86, 1)
        node(0, 0, 2.4)
        node(hand.0, hand.1, 1.5)
    }

    private func supplies() {
        cornerMarks(46, 31)
        for i in 0..<8 {
            let x = -58 - CGFloat(i) * 9
            let h = CGFloat(i % 3) * 2
            trace(
                [(x, 5), (x, -9 - h), (x + 2.5, -14 - h), (x + 5, -9 - h), (x + 5, 5)], 0.72, 0.8,
                fill: i < 5 ? 0.6 : 0.04)
            box(x, 7, 5, 2, 0.65)
        }
        trace([(-11, -19), (-11, -25), (11, -25), (11, -19)], 0.86, 2.4)
        trace(
            [(-31, -13), (-25, -19), (25, -19), (31, -13), (31, 18), (26, 23), (-26, 23), (-31, 18)], 0.97, 1.8,
            fill: 0.11)
        for s: CGFloat in [-1, 1] {
            box(s * 21 - 2, -18, 4, 40, 0.46)
            trace([(s * 31, -4), (s * 13, -4)], 0.9, 1.6)
            box(s * 21 - 3, -9, 6, 11, 0.78)
        }
        box(-3.5, -9, 7, 22, 1)
        box(-11, -1.5, 22, 7, 1)
        for row in 0..<3 {
            for column in 0..<7 {
                let y = CGFloat(row) * 11 - 14
                box(55 + CGFloat(column) * 7, y, 5, 6, column < 6 - row ? 0.84 : 0.18)
            }
        }
    }

    // A row of input tiles with a stepped status bar, distinct from the
    // original supply readout and the central aiming reticle.
    private func commandDisplay() {
        let row: [Vertex] = [(0, -1), (1, 0), (0, 1), (-1, 0), (0, -1)]
        for (index, direction) in row.enumerated() {
            let x = CGFloat(index - 2) * 27
            let bright = index < 3
            trace([(x - 11, -11), (x + 7, -11), (x + 11, -7), (x + 11, 11), (x - 11, 11)],
                  bright ? 0.95 : 0.48, 1.1, fill: bright ? 0.18 : 0.03)
            let (dx, dy) = direction
            let arrow: [Vertex] = [(x - dy * 6, dx * 6), (x + dx * 6, dy * 6), (x + dy * 6, -dx * 6)]
            trace(arrow, bright ? 1 : 0.6, 2.2)
            trace([(x - dx * 6, -dy * 6), (x + dx * 4, dy * 4)], bright ? 1 : 0.6, 2.2)
        }
        trace([(-84, 11), (-84, -17), (-77, -24), (-14, -24), (-9, -19), (64, -19)], 0.65, 1)
        trace([(-65, 19), (66, 19), (78, 7), (78, -10)], 0.56, 1)
        for i in 0..<15 { box(-65 + CGFloat(i) * 8.8, 23, 6, 3, i < 9 ? 0.83 : 0.2) }
        node(-14, -24, 1.8)
        node(78, 7, 1.5)
    }

    private func equipmentProfile() {
        // Broad contour, offset tag and registration marks.
        trace([(-73, -8), (-50, -8), (-41, -14), (29, -14), (44, -8), (44, 2),
               (19, 3), (12, 10), (-34, 10), (-46, 3), (-73, 13)], 0.93, 1.5, fill: 0.22)
        trace([(-56, -3), (-45, -3), (-39, 1), (-56, 5)], 0.74, 1, fill: 0.05)
        trace([(-24, -14), (-20, -22), (-4, -22), (1, -14)], 0.92, 1.4, fill: 0.23)
        trace([(-31, 10), (-35, 24), (-25, 24), (-19, 10)], 0.87, 1.2, fill: 0.18)
        trace([(-6, 10), (-2, 25), (12, 24), (8, 10)], 0.9, 1.2, fill: 0.3)
        box(44, -6, 24, 4, 0.81)
        box(67, -8, 11, 8, 0.63)
        for i in 0..<7 { box(4 + CGFloat(i) * 5, -8, 3, 6, 0.68) }
        for i in 0..<31 { box(-75 + CGFloat(i) * 5, 30, 1, i % 5 == 0 ? 6 : 2, 0.58) }
        trace([(-48, -12), (-62, -26), (-86, -26)], 0.46, 1)
        trace([(38, 7), (49, 18), (82, 18)], 0.52, 1)
        node(-62, -26, 1.4)
        node(49, 18, 1.6)
        box(-32, -7, 22, 2, 0.83)
    }

    private func sights(optics: Bool) {
        cornerMarks(optics ? 46 : 62, 30)
        if optics {
            ring(25, 0.78, 1.4)
            for i in 0..<4 {
                let start = Double(i) * 90
                arc(31, start + 7, start + 68, 0.76, 2.6)
            }
            for side: CGFloat in [-1, 1] {
                for i in 0..<3 {
                    let x = side * (59 + CGFloat(i) * 10)
                    trace([(x, -12), (x + side * 6, 0), (x, 12)], 0.8 - Double(i) * 0.2, 2)
                }
            }
        } else {
            for i in 0..<5 {
                let y = CGFloat(i) * 11 - 22
                trace([(-43, y), (-30, y)], 0.65, 1.3)
                box(30, y, CGFloat(4 + i * 3), 2, 0.76)
            }
            trace([(-18, -8), (0, 11), (18, -8)], 0.82, 2)
        }
        for s: CGFloat in [-1, 1] {
            trace([(s * 6, 0), (s * 38, 0)], 0.96, 1.4)
            trace([(0, s * 6), (0, s * 32)], 0.94, 1.3)
            for i in 1...4 {
                let t = s * CGFloat(i) * 5
                trace([(t, -2), (t, 2)], 0.8, 0.9)
            }
        }
        node(0, 0, 2.3)
    }

    private func magazine() {
        cornerMarks(51, 31)
        for i in 0..<5 {
            let x = CGFloat(i) * 16 - 32
            let y: CGFloat = i == 2 ? -6 : 0
            trace(
                [
                    (x - 5, y + 16), (x - 5, y - 6), (x - 3, y - 10), (x - 3, y - 16), (x, y - 22),
                    (x + 3, y - 16), (x + 3, y - 10), (x + 5, y - 6), (x + 5, y + 16)
                ], 0.9, 1, fill: i == 2 ? 0.6 : 0.15)
            box(x - 5, y + 18, 10, 3, 0.84)
            box(x - 3, y - 10, 6, 2, 0.92)
        }
    }

    private func armor() {
        for side: CGFloat in [-1, 1] {
            for (x, y) in [(CGFloat(53), 0.0), (76, -13), (76, 13), (99, 0)] {
                let hex = (0..<6).map { index -> Vertex in
                    let point = polar(CGFloat(index) * .pi / 3, 13)
                    return (x * side + point.0, CGFloat(y) + point.1)
                }
                trace(hex, 0.44, 0.9, fill: x == 53 ? 0.18 : 0.04)
            }
            if variant == 0 {
                trace([(0, -31), (side * 27, -20), (side * 23, 7), (side * 15, 21), (0, 32)], 0.94, 1.6, fill: 0.16)
                for i in 0..<3 {
                    let y = CGFloat(i) * 9 - 16
                    trace([(0, y + 9), (side * 16, y)], 0.9, 2.4)
                }
                continue
            }
            if variant == 2 {
                trace(
                    [
                        (0, -28), (side * 15, -25), (side * 24, -15), (side * 27, 0),
                        (side * 20, 18), (side * 10, 26), (0, 28)
                    ], 0.9, 1.6, fill: 0.18)
                trace([(0, -8), (side * 22, -12), (side * 17, 0), (side * 4, 5), (0, 2)], 1, 1, fill: 0.65)
                trace([(side * 5, 11), (side * 13, 6), (side * 17, 15), (side * 8, 21)], 0.84, 1.3)
                trace([(side * 5, -26), (side * 3, -15)], 0.68, 2)
                continue
            }
            let s = side
            trace([(s * 2, -17), (s * 14, -26), (s * 26, -21), (s * 20, 0), (s * 2, 8)], 0.97, 1.4, fill: 0.32)
            trace([(s * 29, -19), (s * 39, -10), (s * 38, 1), (s * 25, -4)], 0.76, 1.2, fill: 0.19)
            for j in 0..<3 {
                let y = CGFloat(j) * 8
                let x = 19 - CGFloat(j) * 2
                trace([(s * x, y + 4), (s * 2, y + 12), (s * 2, y + 17), (s * x, y + 9)], 0.83, 0.9, fill: 0.22)
            }
            trace([(s * 6, -11), (s * 15, -17), (s * 19, -15)], 0.85, 1.6)
        }
        if variant == 1 {
            trace([(-11, -27), (0, -21), (11, -27)], 0.69, 1.6)
            node(0, -2, 1.7)
        } else if variant == 2 {
            for x in [-4, 0, 4] { box(CGFloat(x) - 1, 13, 2, 9, 0.78) }
        }
    }

    private func plateCarrier() {
        for side: CGFloat in [-1, 1] {
            let s = side
            trace([(s * 2, -17), (s * 10, -20), (s * 14, -32), (s * 26, -30),
                   (s * 31, -16), (s * 25, -4), (s * 33, 5), (s * 30, 27),
                   (s * 19, 32), (s * 2, 29)], 0.94, 1.6, fill: 0.20)
            trace([(s * 13, -21), (s * 23, -19), (s * 20, -9), (s * 8, -8)], 0.75, 1.2)
            for i in 0..<3 { box(min(7 * s, 23 * s), CGFloat(i) * 5 - 5, 16, 2, 0.44) }
            for i in 0..<2 {
                let x = s * (10 + CGFloat(i) * 12)
                trace([(x - 5, 9), (x + 5, 9), (x + 5, 23), (x - 5, 23)], 0.9, 1, fill: 0.28)
                box(x - 5, 12, 10, 2, 0.83)
            }
            // Staggered side plates make a different silhouette from the honeycomb.
            for i in 0..<3 {
                let x = s * (43 + CGFloat(i) * 13)
                trace([(x, -15), (x + s * 8, -10), (x + s * 5, 12), (x - s * 3, 17)],
                      0.74 - Double(i) * 0.16, 1.3, fill: 0.16)
            }
            for y: CGFloat in [-24, 24] {
                trace([(s * 38, y), (s * 77, y), (s * 86, y * 0.64)], 0.54)
                node(s * 77, y, 1.5)
            }
        }
        node(0, -14, 1.7)
    }

    private func sideScan() {
        // Side elevation against a broken scanning arc and registration ticks.
        arc(37, 104, 257, 0.71, 1.5)
        arc(40, 290, 359, 0.49, 1)
        trace([(-31, 31), (-26, 21), (-13, 15), (-12, 7), (-23, -4), (-21, -19),
               (-10, -29), (8, -29), (21, -18), (22, -8), (18, -5), (23, 5),
               (18, 7), (15, 17), (5, 17), (4, 22), (21, 31)], 0.96, 1.55, fill: 0.19)
        trace([(-6, -11), (19, -15), (27, -10), (23, -5), (6, -1), (-2, -3)],
              0.98, 1.4, fill: 0.52)
        ring(6, 0.93, 1.5, center: (-10, -5))
        trace([(-10, 2), (-7, 11), (10, 14)], 0.86, 1.3)
        trace([(-22, 19), (-3, 27), (2, 31)], 0.7, 1.9)
        for i in -4...4 {
            box(48, CGFloat(i) * 6, i % 2 == 0 ? 17 : 8, 1, 0.64)
            box(-84, CGFloat(i) * 6, i % 2 == 0 ? 19 : 12, 1, 0.5)
        }
        trace([(-64, -9), (68, -9), (80, 3)], 0.61)
        node(-10, -5, 1.7)
        node(47, -9, 1.8)
    }

    private func visor() {
        cornerMarks(47, 32)
        trace(
            [
                (-36, 29), (-30, 18), (-11, 10), (-9, 4), (-15, -6), (-14, -20), (-8, -27),
                (7, -27), (14, -21), (15, -7), (9, 4), (12, 11), (30, 18), (36, 29)
            ], 0.9, 1.5, fill: 0.23)
        trace([(-15, -13), (-8, -15), (14, -13), (10, -6), (-9, -6)], 0.95, 1.3, fill: 0.64)
        trace([(-16, 10), (0, 22), (16, 10)], 0.88, 2)
        for y in stride(from: -24, through: 28, by: 4.0) { box(-38, y, 76, 1, 0.21) }
        let scan: CGFloat = alternate ? -10 : 10
        box(-82, scan, 158, 1.4, 0.93)
        node(46, scan, 1.8)
        for i in 0..<6 { box(-86, CGFloat(i) * 5 - 13, CGFloat(12 + i % 3 * 6), 2, 0.48) }
    }

    private func spectrum(width: CGFloat) {
        let phase = CGFloat(seed % 32) / 10
        for x in stride(from: -width, through: width / 2, by: 5.0) {
            let peak = abs(sin(x * 0.2 + phase)) * abs(cos(x * 0.045))
            let h = CGFloat(3 + 30 * peak)
            let alpha = max(0.2, 0.96 - Double(abs(x)) * 0.005)
            box(x, -h, 3, h * 2, alpha)
            box(x, -h - 4, 3, 1, alpha)
        }
        box(-width, 0, width * 1.5, 1, 0.95)
        cornerMarks(57, 33)
    }

    private func orbit() {
        for i in 0..<64 {
            let n = (UInt32(i) &* 2_654_435_761) ^ seed
            box(CGFloat(n % 290) - 174, CGFloat((n >> 14) % 86) - 43, 1.3, 1.3, 0.64)
        }
        for i in 0..<3 {
            let w: CGFloat = 42 + CGFloat(i) * 25
            var plane = context
            plane.rotate(by: .degrees((alternate ? -1 : 1) * (12 + Double(i) * 4)))
            let ellipse = Path(ellipseIn: CGRect(x: -w, y: -14, width: 2 * w, height: 28))
            plane.stroke(ellipse, with: .color(tint.opacity(0.74 - Double(i) * 0.17)), lineWidth: 1)
            let satellite = Path(ellipseIn: CGRect(x: w - 2.5, y: -2.5, width: 5, height: 5))
            plane.fill(satellite, with: .color(tint))
        }
        let globe = Path(ellipseIn: CGRect(x: -20, y: -20, width: 40, height: 40))
        context.fill(
            globe,
            with: .radialGradient(
                Gradient(colors: [tint.opacity(0.85), ink]),
                center: CGPoint(x: -13, y: -16), startRadius: 0, endRadius: 31))
        stroke(globe, 0.8, 1.1)
        arc(24, 183, 279, 0.86, 1.4)
        node(-39, 16)
    }

    private func processor() {
        for sign: CGFloat in [-1, 1] {
            for i in 0..<7 {
                let y = CGFloat(i - 3) * 6
                let x = sign * (40 + CGFloat(i % 3) * 6)
                trace([(sign * 22, y), (x, y), (x + sign * 11, y * 1.6), (x + sign * 29, y * 1.6)], 0.68, 1.2)
                box(sign * 23 - 2.5, y - 1.5, 5, 3, 0.9)
                ring(2, 0.88, center: (x + sign * 31, y * 1.6))
                box(y - 1.5, sign * 25 - 3, 3, 6, 0.78)
            }
        }
        trace([(-21, -16), (-16, -21), (21, -21), (21, 21), (-21, 21)], 0.92, 1.8, fill: 0.13)
        stroke(Path(CGRect(x: -14, y: -14, width: 28, height: 28)), 0.68, 1.2)
        for x in [-9, 2] { for y in [-9, 2] { box(CGFloat(x), CGFloat(y), 7, 7, 0.84) } }
        node(-17, -15, 1.2)
    }

    private func matrix() {
        for i in 0..<38 {
            for j in 0..<7 {
                let x = CGFloat(i - 19) * 6
                let hash = (UInt32(i * 7 + j) &* 2_654_435_761) ^ seed
                if abs(x) > 34, hash % 5 < 3 { box(x, CGFloat(j - 3) * 7, 3, 4, 0.18 + Double(hash % 7) / 18) }
            }
        }
        cornerMarks(31, 29)
        let heights: [CGFloat] = alternate ? [9, 24, 16, 33, 38] : [14, 18, 34, 27, 39]
        for (i, h) in heights.enumerated() {
            let x = CGFloat(i) * 9 - 21
            box(x, 20 - h, 6, h, 0.55 + Double(i) * 0.09)
            box(x, 16 - h, 6, 2, 0.96)
        }
        trace([(-23, 8), (-9, -7), (1, -3), (17, -21)], 0.92, 1.4)
        node(-9, -7)
        node(17, -21)
    }

    private func gear() {
        for side: CGFloat in [-1, 1] {
            for i in 0..<6 {
                let f = CGFloat(i)
                let x = side * (44 + f * 8)
                trace([(x, -13), (x - side * 10, 13)], 0.68 - Double(i) * 0.09, 4.5)
            }
        }
        let teeth = alternate ? 10 : 12
        var outline: [Vertex] = []
        for i in 0..<teeth {
            for (offset, r) in [(0.0, 24.0), (0.14, 31), (0.52, 31), (0.66, 24)] {
                outline.append(polar((CGFloat(i) + CGFloat(offset)) * 2 * .pi / CGFloat(teeth), CGFloat(r)))
            }
        }
        trace(outline, 0.94, 1.6, fill: 0.24)
        ring(17, 0.96, 1.4)
        trace([(-9, 0), (-3, 6), (10, -7)], 1, 3)
    }

    private func layers() {
        cornerMarks(47, 31)
        for i in (0...2).reversed() {
            let y = CGFloat(i) * 12 - 12
            trace([(-30, y), (0, y - 14), (30, y), (0, y + 14)], 0.94, 1.4, fill: i == 0 ? 0.34 : 0.13)
        }
        trace([(-14, -12), (0, -19), (14, -12), (0, -5)], 0.87, 1.3, fill: 0.12)
        node(0, -12)
        for side: CGFloat in [-1, 1] {
            trace([(side * 37, 0), (side * 57, 0), (side * 69, -12), (side * 88, -12)], 0.7)
            node(side * 69, -12, 1.4)
        }
    }
}
