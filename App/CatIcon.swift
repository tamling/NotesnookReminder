import AppKit

/// The cat from the logo, for the menu bar: White on a dark menu bar, dark on a light one.
enum CatIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 19), flipped: true) { _ in
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
            let yellow = NSColor(srgbRed: 1, green: 0.77, blue: 0.24, alpha: 1)
            let dark = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1)
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let cat = isDark ? NSColor.white : dark
            let hole = isDark ? dark : NSColor.white
            var path: NSBezierPath

            // Rope
            path = NSBezierPath()
            path.move(to: p(12.2, 0))
            path.curve(to: p(12.4, 2.4), controlPoint1: p(11.7, 0.9), controlPoint2: p(12.9, 1.3))
            path.lineWidth = 1.1
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            yellow.setStroke()
            path.stroke()

            // Clock
            yellow.setFill()
            NSBezierPath(ovalIn: NSRect(x: 9.7, y: 1.9, width: 5.4, height: 5.4)).fill()

            // Clock hands
            path = NSBezierPath()
            path.move(to: p(12.4, 3.2))
            path.line(to: p(12.4, 4.7))
            path.line(to: p(13.5, 5.3))
            path.lineWidth = 0.8
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            dark.setStroke()
            path.stroke()

            // Cat
            path = NSBezierPath()
            path.move(to: p(2.6, 19))
            path.curve(to: p(2.9, 6.6), controlPoint1: p(1.7, 14.5), controlPoint2: p(2.1, 10.5))
            path.curve(to: p(4.2, 6.1), controlPoint1: p(3.1, 5.7), controlPoint2: p(3.6, 5.6))
            path.line(to: p(7.6, 8.7))
            path.curve(to: p(12.4, 8.7), controlPoint1: p(9.2, 8.3), controlPoint2: p(10.8, 8.3))
            path.line(to: p(15.8, 6.1))
            path.curve(to: p(17.1, 6.6), controlPoint1: p(16.4, 5.6), controlPoint2: p(16.9, 5.7))
            path.curve(to: p(17.4, 19), controlPoint1: p(17.9, 10.5), controlPoint2: p(18.3, 14.5))
            path.close()
            cat.setFill()
            path.fill()

            // Eyes
            hole.setFill()
            NSBezierPath(ovalIn: NSRect(x: 5.35, y: 10.55, width: 3.1, height: 3.7)).fill()
            hole.setFill()
            NSBezierPath(ovalIn: NSRect(x: 11.55, y: 10.55, width: 3.1, height: 3.7)).fill()

            // Glint in the eyes
            cat.setFill()
            NSBezierPath(ovalIn: NSRect(x: 6.88, y: 10.88, width: 1.24, height: 1.24)).fill()
            cat.setFill()
            NSBezierPath(ovalIn: NSRect(x: 13.08, y: 10.88, width: 1.24, height: 1.24)).fill()

            // Nose
            path = NSBezierPath()
            path.move(to: p(9, 14.7))
            path.line(to: p(11, 14.7))
            path.line(to: p(10, 15.8))
            path.close()
            yellow.setFill()
            path.fill()

            // Mouth
            path = NSBezierPath()
            path.move(to: p(8, 16.4))
            path.curve(to: p(10, 16.2), controlPoint1: p(8.7, 17.3), controlPoint2: p(9.6, 17.1))
            path.curve(to: p(12, 16.4), controlPoint1: p(10.4, 17.1), controlPoint2: p(11.3, 17.3))
            path.lineWidth = 0.75
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            hole.setStroke()
            path.stroke()
            return true
        }
        image.cacheMode = .never // Redraw when the menu bar changes between light and dark.
        image.accessibilityDescription = "NotesnookReminder"
        return image
    }
}
