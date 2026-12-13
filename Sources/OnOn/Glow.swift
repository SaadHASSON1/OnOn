import AppKit

/// A click-through panel that draws a softly pulsing blue glow around a pinned window's edges.
/// It stays visible whether the real window or its mirror is showing, so you always see what's pinned.
final class GlowPanel: NSPanel {
    static let pad: CGFloat = 20
    private let ring = CAShapeLayer()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let v = NSView()
        v.wantsLayer = true
        v.layer = CALayer()
        ring.fillColor = nil
        ring.strokeColor = NSColor.systemBlue.cgColor
        ring.lineWidth = 3
        ring.shadowColor = NSColor.systemBlue.cgColor
        ring.shadowOffset = .zero
        ring.shadowRadius = 14
        ring.shadowOpacity = 1
        v.layer?.addSublayer(ring)
        contentView = v

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.45
        pulse.duration = 1.3
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ring.add(pulse, forKey: "pulse")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// `r` is the pinned window's frame in Cocoa coordinates.
    func follow(_ r: NSRect) {
        let f = r.insetBy(dx: -Self.pad, dy: -Self.pad)
        if frame != f { setFrame(f, display: false) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inner = NSRect(origin: .zero, size: f.size).insetBy(dx: Self.pad - 1, dy: Self.pad - 1)
        ring.frame = NSRect(origin: .zero, size: f.size)
        ring.path = CGPath(roundedRect: inner, cornerWidth: 16, cornerHeight: 16, transform: nil)
        CATransaction.commit()
    }

    func set(visible: Bool) {
        if visible && !isVisible { orderFrontRegardless() } else if !visible && isVisible { orderOut(nil) }
    }
}
