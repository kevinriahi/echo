import AppKit

/// Lightbulb whose filament is a sound wave.
enum StatusIcon {
    /// With a badge colour the bulb is white on a solid colour; without one it follows the menu bar.
    static func image(badge: NSColor? = nil) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            if let badge {
                badge.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
                NSColor.white.setStroke()
                let inset = NSAffineTransform()
                inset.translateX(by: 1.35, yBy: 1.35)
                inset.scale(by: 0.85)
                inset.concat()
            } else {
                NSColor.black.setStroke()
            }
            let bulb = NSBezierPath()
            bulb.lineWidth = 1.4
            // Glass: circle opening into the neck.
            bulb.appendArc(withCenter: NSPoint(x: 9, y: 10.6), radius: 6, startAngle: -50, endAngle: 230)
            bulb.line(to: NSPoint(x: 6.2, y: 4.6))
            bulb.line(to: NSPoint(x: 11.8, y: 4.6))
            bulb.close()
            bulb.stroke()
            // Base lines.
            for y in [3.0, 1.5] {
                let base = NSBezierPath()
                base.lineWidth = 1.2
                base.move(to: NSPoint(x: 6.8, y: y)); base.line(to: NSPoint(x: 11.2, y: y))
                base.stroke()
            }
            // Waveform filament.
            let wave = NSBezierPath()
            wave.lineWidth = 1.3
            wave.lineCapStyle = .round
            let pts: [(Double, Double)] = [(5.2, 10.6), (6.4, 10.6), (7.2, 13.2), (8.1, 8.2), (9, 12.4), (9.9, 9.0), (10.8, 12.0), (11.6, 10.6), (12.8, 10.6)]
            wave.move(to: NSPoint(x: pts[0].0, y: pts[0].1))
            pts.dropFirst().forEach { wave.line(to: NSPoint(x: $0.0, y: $0.1)) }
            wave.stroke()
            return true
        }
        img.isTemplate = badge == nil
        return img
    }
}
