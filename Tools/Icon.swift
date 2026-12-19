import AppKit

let folder = ".build/AiMonit.iconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ),
      let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.current = context
    let factor = CGFloat(n) / 100
    context.cgContext.scaleBy(x: factor, y: factor)
    let box = NSBezierPath(
      roundedRect: NSRect(x: 8, y: 8, width: 84, height: 84), xRadius: 20, yRadius: 20)
    NSColor(srgbRed: 0.08, green: 0.18, blue: 0.17, alpha: 1).setFill()
    box.fill()
    let wave = NSBezierPath()
    wave.move(to: NSPoint(x: 20, y: 50))
    for (x, y) in [(31, 50), (38, 63), (47, 30), (57, 72), (65, 45), (70, 50), (80, 50)] {
      wave.line(to: NSPoint(x: x, y: y))
    }
    wave.lineWidth = n <= 32 ? 6 : 4
    wave.lineJoinStyle = .round
    wave.lineCapStyle = .round
    NSColor(srgbRed: 0.34, green: 0.88, blue: 0.76, alpha: 1).setStroke()
    wave.stroke()
    NSGraphicsContext.current = nil
    let file = "\(folder)/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: URL(fileURLWithPath: file))
  }
}
