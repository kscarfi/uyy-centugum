import AppKit
import SwiftUI
// Draws the app icon: the notch as a wide-eyed character saying "Uyy!" over the Black Sea.
// Few, large shapes on the macOS icon grid, each a layer lit from above, as in macOS 26 icons.
let out = CommandLine.arguments[1]
func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func circle(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat, _ h: CGFloat? = nil) -> NSBezierPath { let h = h ?? d; return NSBezierPath(ovalIn: NSRect(x: x - d / 2, y: y - h / 2, width: d, height: h)) }

/// The rounded body macOS uses, with corners that curve in gradually.
func squircle(_ r: NSRect) -> NSBezierPath { NSBezierPath(cgPath: RoundedRectangle(cornerRadius: 212, style: .continuous).path(in: r).cgPath) }
func scoped(_ f: () -> Void) { NSGraphicsContext.saveGraphicsState(); f(); NSGraphicsContext.restoreGraphicsState() }
func shadow(_ c: NSColor, _ blur: CGFloat, _ dy: CGFloat, _ k: CGFloat) { let s = NSShadow(); s.shadowColor = c; s.shadowBlurRadius = blur * k; s.shadowOffset = NSSize(width: 0, height: dy * k); s.set() }

/// A layer: soft shadow, gradient, and a thin edge of light on top.
func layer(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor, k: CGFloat, shadow sh: NSColor, blur: CGFloat = 40, dy: CGFloat = -14, rim: CGFloat = 0.5, width: CGFloat = 5) {
    scoped { shadow(sh, blur, dy, k); bottom.setFill(); p.fill() }
    scoped {
        p.addClip()
        NSGradient(starting: top, ending: bottom)!.draw(in: p.bounds, angle: -90)
        guard rim > 0 else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.white.withAlphaComponent(rim).setStroke(); p.lineWidth = width * 2; p.stroke()
        c.setBlendMode(.destinationIn) // the light fades down the shape
        NSGradient(colors: [.white, NSColor.white.withAlphaComponent(0)], atLocations: [0, 0.55], colorSpace: .sRGB)!.draw(in: p.bounds.insetBy(dx: -9, dy: -9), angle: -90)
        c.endTransparencyLayer()
    }
}

func wave(_ base: CGFloat, _ height: CGFloat, _ phase: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 60, y: 60))
    for x in stride(from: CGFloat(60), through: 964, by: 6) { p.line(to: NSPoint(x: x, y: base + height * sin((x / 412 + phase) * 2 * .pi))) }
    p.line(to: NSPoint(x: 964, y: 60)); p.close()
    return p
}

func draw(_ px: Int) {
    let k = CGFloat(px) / 1024, small = px <= 32
    let body = squircle(NSRect(x: 100, y: 100, width: 824, height: 824))
    scoped { shadow(rgb(0x000000, 0.3), 20, -10, k); rgb(0xFF7A4D).setFill(); body.fill() }
    scoped {
        body.addClip()
        NSGradient(colors: [rgb(0xFFC55C), rgb(0xFF8A4C), rgb(0xFF5A5F)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: body.bounds, angle: -90)

        layer(wave(small ? 322 : 330, 30, 0.10), rgb(0x3AD3D6), rgb(0x0D93A8), k: k, shadow: rgb(0x9B2B1E, 0.25))

        // The notch hangs from the top edge.
        let l: CGFloat = small ? 214 : 258, r = 1024 - l, low: CGFloat = small ? 330 : 384, rad: CGFloat = 168, f: CGFloat = 50
        let n = NSBezierPath()
        n.move(to: NSPoint(x: l - f, y: 940)); n.line(to: NSPoint(x: l - f, y: 924))
        n.curve(to: NSPoint(x: l, y: 924 - f), controlPoint1: NSPoint(x: l - f * 0.35, y: 924), controlPoint2: NSPoint(x: l, y: 924 - f * 0.35))
        n.line(to: NSPoint(x: l, y: low + rad))
        n.curve(to: NSPoint(x: l + rad, y: low), controlPoint1: NSPoint(x: l, y: low + rad * 0.34), controlPoint2: NSPoint(x: l + rad * 0.34, y: low))
        n.line(to: NSPoint(x: r - rad, y: low))
        n.curve(to: NSPoint(x: r, y: low + rad), controlPoint1: NSPoint(x: r - rad * 0.34, y: low), controlPoint2: NSPoint(x: r, y: low + rad * 0.34))
        n.line(to: NSPoint(x: r, y: 924 - f))
        n.curve(to: NSPoint(x: r + f, y: 924), controlPoint1: NSPoint(x: r, y: 924 - f * 0.35), controlPoint2: NSPoint(x: r + f * 0.35, y: 924))
        n.line(to: NSPoint(x: r + f, y: 940)); n.close()
        layer(n, rgb(0x1B1B20), rgb(0x050507), k: k, shadow: rgb(0x7A1D18, 0.45), blur: 56, dy: -20, rim: 0)

        // Eyes, looking up at the pointer that woke it.
        let d: CGFloat = small ? 222 : 190, gap: CGFloat = small ? 126 : 112, y: CGFloat = small ? 668 : 690
        for s in [CGFloat(-1), 1] {
            let x = 512 + s * gap
            layer(circle(x, y, d), rgb(0xFFFFFF), rgb(0xDCE6F2), k: k, shadow: rgb(0x000000, 0.5), blur: 18, dy: -6, rim: 0)
            rgb(0x08080B).setFill(); circle(x + 10, y + 24, d * 0.54).fill()
            if !small { NSColor.white.setFill(); circle(x + 32, y + 50, 32).fill() }
        }
        // "Uyy!"
        if !small {
            let m = circle(512, 508, 80, 92)
            layer(m, rgb(0xFF5A5F), rgb(0xFF8A6B), k: k, shadow: .clear, rim: 0)
        }
        layer(wave(small ? 232 : 240, 34, 0.62), rgb(0x18A9BE), rgb(0x06587A), k: k, shadow: rgb(0x02303F, 0.45), blur: 46, dy: 10)

        // Light along the edge of the whole tile.
        let c = NSGraphicsContext.current!.cgContext
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.white.withAlphaComponent(0.55).setStroke(); body.lineWidth = 8; body.stroke()
        c.setBlendMode(.destinationIn)
        NSGradient(colors: [.white, NSColor.white.withAlphaComponent(0.05), NSColor.white.withAlphaComponent(0.45)], atLocations: [0, 0.45, 1], colorSpace: .sRGB)!.draw(in: NSRect(x: 90, y: 90, width: 844, height: 844), angle: -60)
        c.endTransparencyLayer()
    }
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    draw(px)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
