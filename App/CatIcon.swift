import AppKit

/// Cat head for the menu bar. As a template image it follows the light or dark menu bar.
enum CatIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
            let cat = NSBezierPath()
            cat.windingRule = .evenOdd // Eyes and nose are holes.
            cat.move(to: p(3, 1.6))
            cat.line(to: p(6.8, 4.6))
            cat.curve(to: p(11.2, 4.6), controlPoint1: p(8.2, 4.2), controlPoint2: p(9.8, 4.2))
            cat.line(to: p(15, 1.6))
            cat.curve(to: p(16, 2.2), controlPoint1: p(15.5, 1.2), controlPoint2: p(15.9, 1.5))
            cat.curve(to: p(16.7, 10), controlPoint1: p(16.6, 5), controlPoint2: p(17.1, 7.6))
            cat.curve(to: p(9, 16.4), controlPoint1: p(16.1, 14.2), controlPoint2: p(12.8, 16.4))
            cat.curve(to: p(1.3, 10), controlPoint1: p(5.2, 16.4), controlPoint2: p(1.9, 14.2))
            cat.curve(to: p(2, 2.2), controlPoint1: p(0.9, 7.6), controlPoint2: p(1.4, 5))
            cat.curve(to: p(3, 1.6), controlPoint1: p(2.1, 1.5), controlPoint2: p(2.5, 1.2))
            cat.close()
            cat.appendOval(in: NSRect(x: 4.5, y: 7.6, width: 2.6, height: 3.2))
            cat.appendOval(in: NSRect(x: 10.9, y: 7.6, width: 2.6, height: 3.2))
            cat.move(to: p(7.9, 11.9))
            cat.line(to: p(10.1, 11.9))
            cat.line(to: p(9, 13.2))
            cat.close()
            NSColor.black.setFill()
            cat.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "NotesnookReminder"
        return image
    }
}
