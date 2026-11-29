import AppKit
// usage: icon <out.png>  — draws the 1024px app icon.
let size = 1024.0
let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let ctx = NSGraphicsContext.current!.cgContext
    let inset = 100.0, rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shape = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath(); ctx.restoreGState()
    ctx.addPath(shape); ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    let bg = CGGradient(colorsSpace: space, colors: [NSColor(red: 0.13, green: 0.12, blue: 0.36, alpha: 1).cgColor,
                                                     NSColor(red: 0.03, green: 0.03, blue: 0.07, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: rect.maxY), end: CGPoint(x: 512, y: rect.minY), options: [])
    let glow = CGGradient(colorsSpace: space, colors: [NSColor(red: 0.45, green: 0.43, blue: 1, alpha: 0.55).cgColor,
                                                       NSColor(red: 0.45, green: 0.43, blue: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 540), startRadius: 0, endCenter: CGPoint(x: 512, y: 540), endRadius: 400, options: [])
    // Tick ring, lit towards the top right with one amber needle.
    let centre = CGPoint(x: 512, y: 512), outer = 330.0, needle = 9
    for i in 0..<72 {
        let angle = Double(i) * 5, delta = abs((angle - Double(needle) * 5 + 540).truncatingRemainder(dividingBy: 360) - 180)
        let length = i == needle ? 58.0 : (i % 6 == 0 ? 40 : 26)
        let r = (90 - angle) * .pi / 180, d = CGPoint(x: cos(r), y: sin(r))
        ctx.move(to: CGPoint(x: centre.x + d.x * outer, y: centre.y + d.y * outer))
        ctx.addLine(to: CGPoint(x: centre.x + d.x * (outer - length), y: centre.y + d.y * (outer - length)))
        ctx.setLineCap(.round); ctx.setLineWidth(i == needle ? 11 : 6)
        ctx.setStrokeColor(i == needle ? NSColor(red: 1, green: 0.74, blue: 0.33, alpha: 1).cgColor
                                       : NSColor.white.withAlphaComponent(max(0.16, 0.9 - delta / 60)).cgColor)
        ctx.strokePath()
    }
    let config = NSImage.SymbolConfiguration(pointSize: 300, weight: .semibold)
    if let plane = NSImage(systemSymbolName: "airplane", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let tinted = NSImage(size: plane.size, flipped: false) { b in plane.draw(in: b); NSColor.white.set(); b.fill(using: .sourceAtop); return true }
        ctx.translateBy(x: 512, y: 512); ctx.rotate(by: .pi / 4)
        tinted.draw(in: CGRect(x: -plane.size.width / 2, y: -plane.size.height / 2, width: plane.size.width, height: plane.size.height))
    }
    return true
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size)); NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
