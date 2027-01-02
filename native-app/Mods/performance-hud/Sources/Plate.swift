import AppKit

private let brass = NSColor(srgbRed: 0.97, green: 0.84, blue: 0.4, alpha: 1)
private let mint = NSColor(srgbRed: 0.56, green: 0.92, blue: 0.78, alpha: 1)
private let muted = NSColor(srgbRed: 0.71, green: 0.77, blue: 0.78, alpha: 1)
private func number(_ n: Double?, _ decimals: Int = 0) -> String {
    guard let n else { return "—" }
    return String(format: "%.*f", decimals, n)
}
struct Display: Equatable {
    var reading = Reading()
    var cpu = "—", gpu = "—", memory = "—", swap = "—"
    var average = "—", low = "—", dims = "—", graphics = "—"
    var options = Options()
    init() {}
    init(_ o: Options, _ r: Reading, _ sample: HostSample?, _ obs: Observation, _ now: Double, _ graphics: String) {
        options = o
        reading = r
        guard o.mode != .minimal else { return }
        cpu = number(sample?.cpu)
        gpu = number(sample?.gpu)
        memory = number(sample?.memoryGiB, 1)
        guard o.mode == .detailed else { return }
        swap = number(sample?.swapGiB, 2)
        if let t = obs.windowTime, now - t < 36 {
            average = number(obs.average, 1)
            low = number(obs.low, 1)
        }
        if let t = obs.layerTime, now - t < 15 { dims = obs.dimensions ?? "—" }
        self.graphics = graphics
    }
}
@MainActor final class Plate: NSView {
    var data = Display() { didSet { if oldValue != data { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    private let shade: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.94)
        s.shadowOffset = NSSize(width: 0, height: -0.7)
        s.shadowBlurRadius = 2
        return s
    }()
    private func label(
        _ t: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ ink: NSColor = .white,
        _ weight: NSFont.Weight = .medium, right: Bool = false, mono: Bool = false, track: CGFloat = 0
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .shadow: shade,
            .font: mono
                ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: ink, .kern: track,
        ]
        let left = right ? x - (t as NSString).size(withAttributes: attributes).width : x
        (t as NSString).draw(at: NSPoint(x: left, y: y), withAttributes: attributes)
    }
    private func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill()
        NSRect(x: x, y: y, width: w, height: h).fill()
    }
    private func capsule(_ text: String, _ small: String, _ side: Bool) {
        let width: CGFloat = 188
        let x: CGFloat = side ? bounds.width - width : 0
        let font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        let natural = (text as NSString).size(withAttributes: [.font: font]).width
        let factor = min(1, (width - 12) / max(1, natural))
        let content = min(width, max(small.isEmpty ? 0 : 146, ceil(natural * factor) + 14))
        let left = x + (side ? 0 : width - content)
        if data.options.alpha > 0 {
            NSColor.black.withAlphaComponent(data.options.alpha).setFill()
            NSBezierPath(
                roundedRect: CGRect(x: left, y: 0, width: content, height: bounds.height), xRadius: 5, yRadius: 5
            ).fill()
        }
        label(
            text, left + 7, 3, 14 * factor, side && data.reading.state == .on ? mint : .white, .semibold, mono: true
        )
        if !small.isEmpty { label(small, left + 7, 24, 12, brass, .medium, mono: true) }
    }
    // A small CPU bitmap avoids allocating a Metal drawing context for each panel.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 1
        let width = Int(ceil(frame.width * scale))
        let height = Int(ceil(frame.height * scale))
        guard width > 0, height > 0, width <= 8192, height <= 2048, bounds.width > 0, bounds.height > 0,
            let layer,
            let bitmap = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            layer?.contents = nil
            return
        }
        bitmap.translateBy(x: 0, y: CGFloat(height))
        bitmap.scaleBy(x: CGFloat(width) / bounds.width, y: -CGFloat(height) / bounds.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contentsScale = scale
        layer.contents = bitmap.makeImage()
        CATransaction.commit()
    }
    private func paint() {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        let o = data.options
        let r = data.reading
        if o.mode != .detailed {
            let show = o.mode == .standard
            let load = [o.cpu ? "CPU \(data.cpu)%" : "", o.gpu ? "GPU \(data.gpu)%" : ""].filter { !$0.isEmpty }
                .joined(separator: "   ")
            capsule(r.pair, show ? load : "", false)
            capsule(r.status, show && o.memory ? "统一内存  \(data.memory) GiB" : "", true)
            return
        }
        let w = bounds.width
        let h = bounds.height
        if o.alpha > 0 {
            let path = NSBezierPath()
            path.move(to: .zero)
            for p in [CGPoint(x: w - 12, y: 0), CGPoint(x: w, y: 12), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)] {
                path.line(to: p)
            }
            path.close()
            NSColor(srgbRed: 0.035, green: 0.066, blue: 0.082, alpha: o.alpha).setFill()
            path.fill()
            bar(0, 0, 3, 29, brass)
            bar(12, 79, w - 24, 0.6, muted.withAlphaComponent(0.38))
        }
        label("提交 FPS", 13, 7, 11, brass, .bold)
        label("呈现 FPS", 91, 7, 11, brass, .bold)
        label("MetalFX  ·  " + r.target, w - 14, 7, 11, brass, .bold, right: true)
        label(r.game.map(String.init) ?? "—", 12, 20, 26, .white, .bold, mono: true)
        label(r.screen.map(String.init) ?? "—", 90, 20, 26, mint, .bold, mono: true)
        label(r.state.rawValue, w - 14, 24, 17, r.state == .on ? mint : .white, .semibold, right: true)
        label("30s  均值  " + data.average, 13, 55, 13, .white, .semibold, mono: true)
        label("1% Low  " + data.low, w - 14, 55, 13, .white, .semibold, right: true, mono: true)
        for (x, name, value) in [(13.0, "CPU", data.cpu), (153.0, "GPU", data.gpu)] {
            label(name, x, 87, 12, .white, .semibold)
            bar(x + 32, 93, 48, 4, muted.withAlphaComponent(0.45))
            if let p = Double(value) { bar(x + 32, 93, 48 * p / 100, 4, brass) }
            label(value + "%", x + 125, 85, 14, .white, .semibold, right: true, mono: true)
        }
        label("统一内存  " + data.memory + " GiB", 13, 111, 13, .white, .medium, mono: true)
        label("Swap   " + data.swap + " GiB", 153, 111, 13, .white, .medium, mono: true)
        if h > 140 {
            if o.graphics { label(data.graphics, 13, 135, 11, brass) }
            if o.resolution { label(data.dims, 113, 135, 11, .white) }
            if o.source { label(r.source, w - 14, 135, 11, brass, .medium, right: true) }
        }
    }
}
@MainActor final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let plate = Plate(frame: .zero)
    init() {
        super.init(
            contentRect: .init(x: 0, y: 0, width: 300, height: 65), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        plate.wantsLayer = true
        plate.layerContentsRedrawPolicy = .onSetNeedsDisplay
        contentView = plate
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if screen?.frame.contains(frameRect) == true { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }
    func follow(_ l: Layout) {
        var pos = l.rect
        pos.origin.y = (NSScreen.screens.first?.frame.maxY ?? 0) - pos.maxY
        if frame != pos || plate.bounds.size != l.design {
            setFrame(pos, display: false)
            plate.bounds = CGRect(origin: .zero, size: l.design)
            plate.needsDisplay = true
        }
        if !isVisible { orderFrontRegardless() }
    }
}
