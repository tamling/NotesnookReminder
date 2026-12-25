import AppKit

/// Die Schnur: am Symbol anfassen, in beliebige Richtung ziehen, loslassen.
@MainActor
final class RopeController {
    var onClick: (() -> Void)?
    var onTimer: ((_ minutes: Int, _ at: NSPoint) -> Void)?
    private var overlays: [NSPanel] = []
    private var timer: Timer?
    private var origin = NSPoint.zero
    private var pulled = false

    /// Fragt Mausposition und Taste selbst ab. So klappt das Ziehen auch weit weg vom Symbol.
    func begin(at point: NSPoint) {
        guard timer == nil else { return }
        origin = point
        pulled = false
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func step() {
        let mouse = NSEvent.mouseLocation
        let minutes = Rope.minutes(distance: Double(hypot(mouse.x - origin.x, mouse.y - origin.y)))
        if NSEvent.pressedMouseButtons & 1 == 0 {
            timer?.invalidate()
            timer = nil
            overlays.forEach { $0.orderOut(nil) }
            overlays = []
            if minutes > 0 { onTimer?(minutes, mouse) } else if !pulled { onClick?() }
            return
        }
        if minutes > 0 && !pulled {
            pulled = true
            overlays = NSScreen.screens.map(makeOverlay)
        }
        for panel in overlays {
            (panel.contentView as? RopeView)?.show(from: origin, to: mouse, minutes: minutes)
        }
    }

    private func makeOverlay(_ screen: NSScreen) -> NSPanel {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = RopeView()
        panel.setFrame(screen.frame, display: false)
        panel.orderFrontRegardless()
        return panel
    }
}

final class RopeView: NSView {
    private var from = NSPoint.zero, to = NSPoint.zero, minutes = 0

    func show(from: NSPoint, to: NSPoint, minutes: Int) {
        (self.from, self.to, self.minutes) = (from, to, minutes)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let window = window else { return }
        let a = window.convertPoint(fromScreen: from), b = window.convertPoint(fromScreen: to)
        let color = minutes > 0 ? NSColor.controlAccentColor : NSColor.systemGray

        // Kurz hängt die Schnur durch, weit gezogen ist sie straff.
        let sag = max(0, 60 - hypot(b.x - a.x, b.y - a.y) / 8)
        let rope = NSBezierPath()
        rope.move(to: a)
        rope.curve(to: b, controlPoint1: NSPoint(x: a.x + (b.x - a.x) / 3, y: a.y + (b.y - a.y) / 3 - sag),
                   controlPoint2: NSPoint(x: a.x + (b.x - a.x) * 2 / 3, y: a.y + (b.y - a.y) * 2 / 3 - sag))
        rope.lineWidth = 3
        rope.lineCapStyle = .round
        color.setStroke()
        rope.stroke()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: b.x - 8, y: b.y - 8, width: 16, height: 16)).fill()

        let end = Date().addingTimeInterval(Double(minutes) * 60)
        let text = minutes > 0
            ? "\(Rope.label(minutes))  ·  \(end.formatted(date: .omitted, time: .shortened))" : "Loslassen bricht ab"
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold), .foregroundColor: NSColor.white])
        let size = label.size()
        var box = NSRect(x: b.x + 18, y: b.y - size.height - 22, width: size.width + 24, height: size.height + 12)
        if box.maxX > bounds.maxX { box.origin.x = b.x - 18 - box.width }
        if box.minY < bounds.minY { box.origin.y = b.y + 18 }
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        label.draw(at: NSPoint(x: box.minX + 12, y: box.minY + 6))
    }
}
