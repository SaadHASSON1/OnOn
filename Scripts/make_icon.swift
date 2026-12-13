// Draws the OnOn app icon into an .iconset folder: two stacked windows, the front one pinned.
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ s: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s), pixelsHigh: Int(s), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let bg = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bgPath = NSBezierPath(roundedRect: bg, xRadius: bg.width * 0.225, yRadius: bg.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.24, alpha: 1),
                        NSColor(calibratedRed: 0.93, green: 0.17, blue: 0.47, alpha: 1)])!.draw(in: bgPath, angle: -60)

    let w = bg.width * 0.52, h = bg.width * 0.40, r = bg.width * 0.06
    // back window
    let back = NSRect(x: bg.minX + bg.width * 0.14, y: bg.minY + bg.height * 0.40, width: w, height: h)
    NSColor(white: 1, alpha: 0.38).setFill()
    NSBezierPath(roundedRect: back, xRadius: r, yRadius: r).fill()
    // front window
    let front = NSRect(x: bg.minX + bg.width * 0.34, y: bg.minY + bg.height * 0.18, width: w, height: h)
    let shadow = NSShadow(); shadow.shadowBlurRadius = s * 0.03; shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.shadowColor = NSColor(white: 0, alpha: 0.3); shadow.set()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: front, xRadius: r, yRadius: r).fill()
    NSShadow().set()
    // title bar dots
    let d = bg.width * 0.035
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: front.minX + d * (1 + CGFloat(i) * 1.6), y: front.maxY - d * 2, width: d, height: d)).fill()
    }
    // pin head
    let pr = bg.width * 0.09
    let pin = NSRect(x: front.maxX - pr * 1.1, y: front.maxY - pr * 0.9, width: pr * 1.6, height: pr * 1.6)
    NSColor(calibratedRed: 0.2, green: 0.12, blue: 0.35, alpha: 1).setFill()
    NSBezierPath(ovalIn: pin).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: pin.insetBy(dx: pr * 0.5, dy: pr * 0.5)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(px).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
