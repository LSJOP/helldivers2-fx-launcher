// Build-only artwork: reuse the icon's existing artwork and overlay a compact BETA badge.
import AppKit

let source = URL(fileURLWithPath: CommandLine.arguments[1])
guard let icon = NSImage(contentsOf: source) else { fatalError("Cannot open base icon") }
let fm = FileManager.default
let work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let iconset = work.appendingPathComponent("Beta.iconset", isDirectory: true)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: work) }

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let side = CGFloat(pixels)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Cannot create graphics context") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        let badge = NSRect(x: side * 0.49, y: side * 0.15, width: side * 0.38, height: side * 0.20)
        NSColor(srgbRed: 0.99, green: 0.76, blue: 0.18, alpha: 1).setFill()
        NSBezierPath(roundedRect: badge, xRadius: side * 0.035, yRadius: side * 0.035).fill()
        let label = NSAttributedString(string: "BETA", attributes: [
            .font: NSFont.systemFont(ofSize: side * 0.113, weight: .heavy), .foregroundColor: NSColor.black
        ])
        let labelSize = label.size()
        label.draw(at: NSPoint(x: badge.midX - labelSize.width / 2, y: badge.midY - labelSize.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else { fatalError("Cannot encode Beta artwork") }
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try png.write(to: iconset.appendingPathComponent(name))
    }
}

let compiled = work.appendingPathComponent("AppIcon.icns")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", "-o", compiled.path, iconset.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { fatalError("Cannot compile Beta artwork") }
try Data(contentsOf: compiled).write(to: source, options: .atomic)
