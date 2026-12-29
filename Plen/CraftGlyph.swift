import AppKit
import SwiftUI

/// The aircraft's silhouette: SF Symbols' airplane, or a drawn helicopter (SF Symbols has none).
/// Both point east, so callers rotate them by `track - 90` the same way.
struct CraftGlyph: View {
    let helicopter: Bool
    var size: CGFloat = 12

    var body: some View {
        if helicopter {
            HelicopterShape()
                .fill(.foreground)
                .frame(width: size * 1.35, height: size * 1.35)
        } else {
            Image(systemName: "airplane").font(.system(size: size, weight: .semibold))
        }
    }

    /// A template image for the menu bar, which only takes images.
    static let menuBarHelicopter: NSImage = {
        let side: CGFloat = 16
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            // Point north, like the menu bar's upright airplane.
            let path = HelicopterShape().path(in: rect)
                .applying(CGAffineTransform(translationX: side / 2, y: side / 2).rotated(by: -.pi / 2)
                    .translatedBy(x: -side / 2, y: -side / 2))
            NSColor.black.setFill()
            let context = NSGraphicsContext.current!.cgContext
            context.addPath(path.cgPath)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Helicopter"
        return image
    }()
}

/// Seen from above, nose to the east: a crossed main rotor over the cabin, a tail boom and tail rotor.
struct HelicopterShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * s, y: c.y + y * s) }

        let cabin = Path(ellipseIn: CGRect(origin: p(-0.34, -0.29), size: CGSize(width: 0.86 * s, height: 0.58 * s)))
        let boom = Path(roundedRect: CGRect(origin: p(-0.9, -0.08), size: CGSize(width: 0.7 * s, height: 0.16 * s)),
                        cornerRadius: 0.08 * s)
        let tailRotor = Path(roundedRect: CGRect(origin: p(-0.98, -0.3), size: CGSize(width: 0.16 * s, height: 0.6 * s)),
                             cornerRadius: 0.08 * s)

        var shape = cabin.union(boom).union(tailRotor)
        let hub = p(0.08, 0)
        for angle in [CGFloat.pi / 4, -CGFloat.pi / 4] {
            let blade = Path(roundedRect: CGRect(x: -0.98 * s, y: -0.075 * s, width: 1.96 * s, height: 0.15 * s),
                             cornerRadius: 0.075 * s)
                .applying(CGAffineTransform(translationX: hub.x, y: hub.y).rotated(by: angle))
            shape = shape.union(blade)
        }
        return shape
    }
}
