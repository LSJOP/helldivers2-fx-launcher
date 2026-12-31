// Native decoder and point-space comparison for script/ui_release_gate.py --visual.
import AppKit
import Foundation
import ImageIO

struct Request: Decodable {
    struct Asset: Decodable { let path, bundle: String; let pixels: [Int] }
    struct Pair: Decodable {
        struct Region: Decodable {
            let name: String
            let reference, candidate: [Int]
            let tolerance: Double
        }
        let reference, candidate: String
        let regions: [Region]
    }
    let native: String
    let bundle: String?
    let images: [Asset]
    let pairs: [Pair]
}
struct Difference: Encodable {
    let file: String, region: String
    let changed: Double
    let passed: Bool
}
enum Failure: Error { case image(String), geometry(String) }
let fm = FileManager.default
func verify(_ image: NSImage?, _ name: String, _ pixels: [Int]) throws {
    guard let image, image.isValid, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
          pixels.isEmpty || pixels == [cg.width, cg.height] else { throw Failure.image(name) }
    var bytes = [UInt8](repeating: 0, count: 32 * 32 * 4)
    let visible = bytes.withUnsafeMutableBytes { raw -> Bool in
        guard let context = CGContext(data: raw.baseAddress, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        return raw.contains(where: { $0 > 0 })
    }
    guard visible else { throw Failure.image(name) }
}
func assets(_ request: Request) throws {
    let source = URL(fileURLWithPath: request.native)
    let app = request.bundle.flatMap { Bundle(path: $0) }
    if request.bundle != nil && app == nil { throw Failure.image("application bundle") }
    for image in request.images {
        try autoreleasepool {
            let direct = source.appendingPathComponent(image.path)
            let svg = direct.pathExtension == "svg"
            let expected = svg ? [] : image.pixels
            try verify(NSImage(contentsOf: direct), image.path, expected)
            if let app, let resources = app.resourceURL {
                if let name = image.bundle.split(separator: "#").last, image.bundle.hasPrefix("Assets.car#") {
                    if name == "AppIcon" { return }
                    try verify(app.image(forResource: String(name)), image.bundle, expected)
                } else {
                    try verify(NSImage(contentsOf: resources.appendingPathComponent(image.bundle)), image.bundle, expected)
                }
            }
        }
    }
    if let app {
        let icon = app.url(forResource: "AppIcon", withExtension: "icns")
        try verify(icon.flatMap { NSImage(contentsOf: $0) }, "AppIcon.icns", [])
    }
}
// Average each 2x2 display-pixel square to one point in sRGB before matching.
func window(_ path: String) throws -> [UInt8] {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == 2360, image.height == 1700
    else { throw Failure.geometry(path) }
    var bytes = [UInt8](repeating: 0, count: 1180 * 850 * 4)
    try bytes.withUnsafeMutableBytes { raw in
        guard let context = CGContext(data: raw.baseAddress, width: 1180, height: 850,
                                      bitsPerComponent: 8, bytesPerRow: 4720, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.image(path) }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1180, height: 850))
    }
    return bytes
}
func compare(_ pair: Request.Pair) throws -> [Difference] {
    let base = try window(pair.reference), sample = try window(pair.candidate)
    return try pair.regions.map { region in
        let a = region.reference, b = region.candidate
        guard [a, b].allSatisfy({ rect in
            rect.count == 4 && rect[0] >= 0 && rect[1] >= 0 && rect[2] > 0 && rect[3] > 0 &&
            rect[0] + rect[2] <= 1180 && rect[1] + rect[3] <= 850
        }), a.suffix(2) == b.suffix(2) else { throw Failure.geometry(region.name) }
        var changed = 0
        for y in 0..<a[3] {
            var p = ((a[1] + y) * 1180 + a[0]) * 4, q = ((b[1] + y) * 1180 + b[0]) * 4
            for _ in 0..<a[2] {
                if abs(Int(base[p]) - Int(sample[q])) > 32 ||
                    abs(Int(base[p+1]) - Int(sample[q+1])) > 32 ||
                    abs(Int(base[p+2]) - Int(sample[q+2])) > 32 { changed += 1 }
                p += 4; q += 4
            }
        }
        let ratio = Double(changed) / Double(a[2] * a[3])
        return Difference(file: URL(fileURLWithPath: pair.candidate).lastPathComponent, region: region.name,
                          changed: ratio, passed: ratio <= region.tolerance)
    }
}
do {
    let request = try JSONDecoder().decode(Request.self, from: FileHandle.standardInput.readDataToEndOfFile())
    try assets(request)
    let results = try request.pairs.flatMap(compare)
    FileHandle.standardOutput.write(try JSONEncoder().encode(results))
} catch {
    FileHandle.standardError.write(Data("Visual decoding failed \(error)\n".utf8))
    exit(1)
}
