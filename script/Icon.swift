import AppKit

for size in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 195, yRadius: 195)
    NSGradient(
      starting: NSColor(srgbRed: 0.29, green: 0.12, blue: 0.74, alpha: 1),
      ending: NSColor(srgbRed: 0.8, green: 0.45, blue: 1, alpha: 1))!.draw(in: tile, angle: 65)
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: 510, y: 510), radius: 265, startAngle: 56, endAngle: 378)
    ring.lineWidth = 58
    ring.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.65).setStroke()
    ring.stroke()
    let tick = NSBezierPath()
    tick.move(to: NSPoint(x: 378, y: 518))
    tick.line(to: NSPoint(x: 490, y: 405))
    tick.line(to: NSPoint(x: 792, y: 739))
    tick.lineCapStyle = .round
    tick.lineJoinStyle = .round
    tick.lineWidth = 80
    NSColor.white.setStroke()
    tick.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let file = ".build/FocusDesk.iconset/icon_\(size)x\(size)\(scale == 1 ? "" : "@2x").png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
  }
}
