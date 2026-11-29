import AppKit
// usage: logos <airline-logos repo> <out dir>
let args = CommandLine.arguments
let fm = FileManager.default
let repo = URL(fileURLWithPath: args[1])
let out = URL(fileURLWithPath: args[2])
try? fm.removeItem(at: out); try fm.createDirectory(at: out, withIntermediateDirectories: true)

struct Bitmap { var w: Int, h: Int, px: [UInt8] }   // straight (un-premultiplied) RGBA
func load(_ url: URL) -> Bitmap? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let w = img.width, h = img.height
    guard w > 0, h > 0, w <= 1200, h <= 1200 else { return nil }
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
/// Crop away fully transparent margins.
func trimmed(_ b: Bitmap) -> Bitmap? {
    var x0 = b.w, x1 = -1, y0 = b.h, y1 = -1
    for y in 0..<b.h { for x in 0..<b.w where b.px[(y * b.w + x) * 4 + 3] > 12 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
    guard x1 >= x0, y1 >= y0 else { return nil }
    let w = x1 - x0 + 1, h = y1 - y0 + 1
    var px = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h { let src = ((y + y0) * b.w + x0) * 4; px.replaceSubrange((y * w * 4)..<((y + 1) * w * 4), with: b.px[src..<(src + w * 4)]) }
    return Bitmap(w: w, h: h, px: px)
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
        guard lum(b.px[i], b.px[i + 1], b.px[i + 2]) < 0.11 else { continue }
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
    // Shown 16pt tall, so 36px of height covers 2x with a little to spare; never wider than 8:1.
    let scale = min(36 / Double(b.h), 288 / Double(b.w), 1)
    let w = max(1, Int((Double(b.w) * scale).rounded())), h = max(1, Int((Double(b.h) * scale).rounded()))
    let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    small.interpolationQuality = .high
    small.draw(ctx.makeImage()!, in: CGRect(x: 0, y: 0, width: w, height: h))
    try! NSBitmapImageRep(cgImage: small.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

// Full logos (wordmarks) are preferred; the square marks are the fallback.
let banners = ["radarbox_banners", "fr24_banners", "avcodes_banners"], marks = ["flightaware_logos", "radarbox_logos"]
func candidates(_ dirs: [String], _ code: String) -> [(Bitmap, Stats)] {
    dirs.compactMap { load(repo.appendingPathComponent($0).appendingPathComponent(code + ".png")) }.compactMap(trimmed).map { ($0, stats($0)) }
}
var codes = Set<String>()
for d in ["radarbox_banners", "fr24_banners"] + marks {
    for f in try fm.contentsOfDirectory(atPath: repo.appendingPathComponent(d).path) where f.hasSuffix(".png") { codes.insert(String(f.dropLast(4))) }
}
var full = 0, fallback = 0
for code in codes.sorted() where code.count == 3 && code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
    // A usable full logo has a transparent background and is wider than it is tall.
    // Among those, the widest reads best at a fixed small height (one line beats two).
    let wide = candidates(banners, code).filter { $0.1.transparent > 0.12 && $0.0.w >= $0.0.h * 2 && $0.0.h >= 14 }
    var pick: Bitmap
    if let best = wide.max(by: { min(Double($0.0.w) / Double($0.0.h), 8) + Double($0.0.h) / 1000 < min(Double($1.0.w) / Double($1.0.h), 8) + Double($1.0.h) / 1000 }) {
        pick = best.0; full += 1
    } else if let best = candidates(marks, code).max(by: { a, b in
        func score(_ s: Stats, _ bm: Bitmap) -> Double { (s.transparent > 0.12 ? 5 : 0) + Double(bm.h) / 100 }
        return score(a.1, a.0) < score(b.1, b.0)
    }) {
        pick = best.0; fallback += 1
        if best.1.transparent <= 0.12 { save(pick, to: out.appendingPathComponent(code + ".png")); continue }
    } else { continue }
    lighten(&pick)
    save(pick, to: out.appendingPathComponent(code + ".png"))
}
print("full logos \(full), mark fallbacks \(fallback)")
