import AppKit
// usage: logos <flightaware dir> <radarbox dir> <out dir>
let args = CommandLine.arguments
let fm = FileManager.default
let out = URL(fileURLWithPath: args[3])
try? fm.removeItem(at: out); try fm.createDirectory(at: out, withIntermediateDirectories: true)

struct Bitmap { var w: Int, h: Int, px: [UInt8] }   // straight (un-premultiplied) RGBA
func load(_ url: URL) -> Bitmap? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let w = img.width, h = img.height
    guard w > 0, h > 0, w <= 512, h <= 512 else { return nil }
    var px = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    for i in stride(from: 0, to: px.count, by: 4) {
        let a = Int(px[i + 3]); if a > 0 && a < 255 { for c in 0..<3 { px[i + c] = UInt8(min(255, Int(px[i + c]) * 255 / a)) } }
    }
    return Bitmap(w: w, h: h, px: px)
}
func lum(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Double {
    func l(_ v: UInt8) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b)
}
struct Stats { var legible: Double, transparent: Double }
func stats(_ b: Bitmap) -> Stats {
    var opaque = 0, bright = 0
    for i in stride(from: 0, to: b.px.count, by: 4) where b.px[i + 3] > 128 {
        opaque += 1; if lum(b.px[i], b.px[i + 1], b.px[i + 2]) > 0.09 { bright += 1 }
    }
    let total = b.w * b.h
    return Stats(legible: opaque == 0 ? 0 : Double(bright) / Double(opaque), transparent: 1 - Double(opaque) / Double(total))
}
/// Lift pixels that would vanish on a dark background, keeping their hue.
func lighten(_ b: inout Bitmap) {
    for i in stride(from: 0, to: b.px.count, by: 4) where b.px[i + 3] > 0 {
        let c = NSColor(srgbRed: CGFloat(b.px[i]) / 255, green: CGFloat(b.px[i + 1]) / 255, blue: CGFloat(b.px[i + 2]) / 255, alpha: 1)
        guard lum(b.px[i], b.px[i + 1], b.px[i + 2]) < 0.09 else { continue }
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let n = NSColor(hue: h, saturation: min(s, 0.45), brightness: max(0.82, 1 - v * 0.3), alpha: 1).usingColorSpace(.sRGB)!
        b.px[i] = UInt8(n.redComponent * 255); b.px[i + 1] = UInt8(n.greenComponent * 255); b.px[i + 2] = UInt8(n.blueComponent * 255)
    }
}
func save(_ b: Bitmap, to url: URL) {
    var px = b.px
    for i in stride(from: 0, to: px.count, by: 4) { let a = Int(px[i + 3]); for c in 0..<3 { px[i + c] = UInt8(Int(px[i + c]) * a / 255) } }
    let ctx = CGContext(data: &px, width: b.w, height: b.h, bitsPerComponent: 8, bytesPerRow: b.w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Trim transparent margins so every logo fills its slot.
    var x0 = b.w, x1 = -1, y0 = b.h, y1 = -1
    for y in 0..<b.h { for x in 0..<b.w where b.px[(y * b.w + x) * 4 + 3] > 12 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
    guard x1 >= x0, let cropped = ctx.makeImage()!.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) else { return }
    // Keep the logo's own aspect ratio, fitted inside a 96px box, with no padding.
    let scale = min(96 / Double(cropped.width), 96 / Double(cropped.height))
    let w = max(1, Int((Double(cropped.width) * scale).rounded())), h = max(1, Int((Double(cropped.height) * scale).rounded()))
    let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    small.interpolationQuality = .high
    small.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
    let rep = NSBitmapImageRep(cgImage: small.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

var codes = Set<String>()
for d in [args[1], args[2]] { for f in try fm.contentsOfDirectory(atPath: d) where f.hasSuffix(".png") { codes.insert(String(f.dropLast(4))) } }
var written = 0, lightened = 0, tiles = 0
for code in codes.sorted() where code.count == 3 && code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
    let candidates = [args[1], args[2]].compactMap { load(URL(fileURLWithPath: $0).appendingPathComponent(code + ".png")) }.map { ($0, stats($0)) }
    guard var best = candidates.max(by: { a, b in
        func score(_ s: Stats, _ bm: Bitmap) -> Double { (s.legible >= 0.4 ? 10 : 0) + (s.transparent > 0.12 ? 5 : 0) + Double(bm.w) / 100 }
        return score(a.1, a.0) < score(b.1, b.0)
    }) else { continue }
    if best.1.transparent > 0.99 { continue }
    if best.1.transparent <= 0.12 { tiles += 1 }
    else if best.1.legible < 0.4 { lighten(&best.0); lightened += 1 }
    save(best.0, to: out.appendingPathComponent(code + ".png")); written += 1
}
print("written \(written), lightened \(lightened), opaque tiles \(tiles)")
