import AppKit

@MainActor
enum CatImage {
    /// Draws the pixel art. scale is the size of one pixel in points.
    static func make(_ phase: Phase, tick: Int, scale: CGFloat) -> NSImage {
        let frame = Cat.frame(phase, tick: tick)
        let size = NSSize(width: CGFloat(Cat.width) * scale, height: CGFloat(Cat.height) * scale)
        return NSImage(size: size, flipped: false) { _ in
            // Without this, thin lines show between the pixels.
            NSGraphicsContext.current?.shouldAntialias = false
            for (y, row) in frame.rows.enumerated() {
                for (x, c) in row.enumerated() {
                    guard let rgb = Cat.color(c, phase) else { continue }
                    NSColor(srgbRed: CGFloat(rgb.0), green: CGFloat(rgb.1), blue: CGFloat(rgb.2), alpha: 1).setFill()
                    NSRect(x: CGFloat(x) * scale,
                           y: CGFloat(frame.rows.count - 1 - y + frame.lift) * scale,
                           width: scale, height: scale).fill()
                }
            }
            return true
        }
    }

    /// A small progress bar, green to orange to red.
    static func meter(_ percent: Double) -> NSImage {
        NSImage(size: NSSize(width: 28, height: 6), flipped: false) { rect in
            NSColor(srgbRed: 0.28, green: 0.28, blue: 0.30, alpha: 1).setFill()
            rect.fill()
            let p = CGFloat(min(100, max(0, percent)))
            let color = p >= 90 ? NSColor.systemRed : (p >= 70 ? NSColor.systemOrange : NSColor.systemGreen)
            color.setFill()
            NSRect(x: 0, y: 0, width: rect.width * p / 100, height: rect.height).fill()
            return true
        }
    }
}
