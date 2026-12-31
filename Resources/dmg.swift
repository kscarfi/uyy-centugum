import AppKit
// Draws the background of the installer window, once at each scale. Finder writes the
// icon names in black on it, so it stays light in dark mode too.
let out = CommandLine.arguments[1], W: CGFloat = 660, H: CGFloat = 420
func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func text(_ s: String, _ size: CGFloat, _ w: NSFont.Weight, _ c: NSColor, top: CGFloat, tracking: CGFloat = 0) {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c, .paragraphStyle: p, .kern: tracking])
    let h = a.size().height
    a.draw(in: NSRect(x: 0, y: H - top - h, width: W, height: h))
}
func wave(_ base: CGFloat, _ height: CGFloat, _ phase: CGFloat) -> NSBezierPath {
    let p = NSBezierPath(); p.move(to: .zero)
    for x in stride(from: CGFloat(0), through: W, by: 4) { p.line(to: NSPoint(x: x, y: base + height * sin((x / 330 + phase) * 2 * .pi))) }
    p.line(to: NSPoint(x: W, y: 0)); p.close(); return p
}
func draw() {
    let all = NSRect(x: 0, y: 0, width: W, height: H)
    NSGradient(colors: [rgb(0xFFFFFF), rgb(0xF6F8FA), rgb(0xEAF2F5)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: all, angle: -90)
    // The icon's sea, far away.
    NSGradient(starting: rgb(0x3AD3D6, 0.20), ending: rgb(0x0D93A8, 0.10))!.draw(in: wave(62, 9, 0.1), angle: -90)
    NSGradient(starting: rgb(0x18A9BE, 0.20), ending: rgb(0x06587A, 0.14))!.draw(in: wave(38, 8, 0.62), angle: -90)
    text("Uyy Çentuğum!", 25, .bold, rgb(0x1D1D1F), top: 34)
    text("Kurmak için simgeyi Uygulamalar'a sürükle", 13.5, .regular, rgb(0x6E6E73), top: 68)
    // Arrow between the two icons, at their middle.
    let y = H - 205, a = NSBezierPath()
    a.move(to: NSPoint(x: 296, y: y)); a.line(to: NSPoint(x: 362, y: y))
    a.move(to: NSPoint(x: 345, y: y + 17)); a.line(to: NSPoint(x: 363, y: y)); a.line(to: NSPoint(x: 345, y: y - 17))
    a.lineWidth = 5; a.lineCapStyle = .round; a.lineJoinStyle = .round
    rgb(0xB4BBC4).setStroke(); a.stroke()
    text("macOS ilk açılışta engellerse: Sistem Ayarları › Gizlilik ve Güvenlik › Yine de Aç", 11, .regular, rgb(0x5A6B74), top: 366)
}
for k in [1, 2] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * k, pixelsHigh: Int(H) * k, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/zemin\(k == 2 ? "@2x" : "").png"))
}
