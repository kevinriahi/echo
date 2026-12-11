// Draws Echo's app icon: a gold lightbulb on midnight blue, its filament a sound wave.
// Usage: swift tools/make_icon.swift <output.iconset dir>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let u = s / 1024

    // Background: rounded square, midnight blue gradient.
    let inset = 100 * u
    let bgRect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: bgRect, xRadius: 185 * u, yRadius: 185 * u)
    NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.20, blue: 0.42, alpha: 1),
               ending: NSColor(srgbRed: 0.04, green: 0.07, blue: 0.18, alpha: 1))!.draw(in: bg, angle: -90)

    // Soft glow behind the bulb.
    let glowCenter = NSPoint(x: 512 * u, y: 580 * u)
    NSGradient(colors: [NSColor(srgbRed: 1, green: 0.80, blue: 0.35, alpha: 0.35), .clear])!
        .draw(in: NSBezierPath(ovalIn: NSRect(x: glowCenter.x - 330 * u, y: glowCenter.y - 330 * u, width: 660 * u, height: 660 * u)),
              relativeCenterPosition: .zero)

    // Glass.
    let gold = NSColor(srgbRed: 0.96, green: 0.76, blue: 0.29, alpha: 1)
    let glass = NSBezierPath()
    glass.appendArc(withCenter: glowCenter, radius: 210 * u, startAngle: -48, endAngle: 228)
    glass.line(to: NSPoint(x: 420 * u, y: 330 * u))
    glass.line(to: NSPoint(x: 604 * u, y: 330 * u))
    glass.close()
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.88, blue: 0.55, alpha: 1), ending: gold)!.draw(in: glass, angle: -90)

    // Screw base.
    let steel = NSColor(srgbRed: 0.80, green: 0.83, blue: 0.88, alpha: 1)
    steel.setFill()
    for (i, y) in [292.0, 248.0, 204.0].enumerated() {
        let w = (184.0 - Double(i) * 16) * u
        NSBezierPath(roundedRect: NSRect(x: 512 * u - w / 2, y: y * u, width: w, height: 30 * u), xRadius: 15 * u, yRadius: 15 * u).fill()
    }

    // Waveform filament.
    let wave = NSBezierPath()
    wave.lineWidth = 34 * u
    wave.lineCapStyle = .round
    wave.lineJoinStyle = .round
    let pts: [(Double, Double)] = [(370, 580), (420, 580), (455, 700), (500, 470), (540, 660), (580, 510), (615, 625), (645, 580), (690, 580)]
    wave.move(to: NSPoint(x: pts[0].0 * u, y: pts[0].1 * u))
    pts.dropFirst().forEach { wave.line(to: NSPoint(x: $0.0 * u, y: $0.1 * u)) }
    NSColor(srgbRed: 0.10, green: 0.15, blue: 0.33, alpha: 1).setStroke()
    wave.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! draw(px).write(to: outDir.appendingPathComponent("icon_\(name).png"))
}
