import AppKit

let folder = URL(fileURLWithPath: "build/App.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(
      x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let base = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 188, yRadius: 188)
    NSGradient(
      starting: NSColor(srgbRed: 0.07, green: 0.18, blue: 0.46, alpha: 1),
      ending: NSColor(srgbRed: 0.12, green: 0.65, blue: 0.99, alpha: 1))!.draw(in: base, angle: 72)
    for i in 0...1 {
      let r = NSRect(x: 235 + i * 149, y: 433 - i * 152, width: 405, height: 312)
      let shape = NSBezierPath(roundedRect: r, xRadius: 54, yRadius: 54)
      NSColor(srgbRed: 0.04, green: 0.2, blue: 0.5, alpha: 0.85).setFill()
      shape.fill()
      (i == 0 ? NSColor.cyan : NSColor.white).setStroke()
      shape.lineWidth = 42
      shape.stroke()
    }
    let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
