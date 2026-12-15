import AppKit
import Foundation

let destination = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
func draw(_ size: Int) -> Data {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: size * 4,
    bitsPerPixel: 32)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let s = CGFloat(size) / 1024
  let transform = NSAffineTransform()
  transform.scale(by: s)
  transform.concat()
  let base = NSBezierPath(
    roundedRect: NSRect(x: 72, y: 72, width: 880, height: 880), xRadius: 200, yRadius: 200)
  NSGradient(
    starting: NSColor(calibratedRed: 0.32, green: 0.22, blue: 0.71, alpha: 1),
    ending: NSColor(calibratedRed: 0.55, green: 0.4, blue: 0.88, alpha: 1))!.draw(
      in: base, angle: 65)
  let shadow = NSShadow()
  shadow.shadowColor = NSColor.black.withAlphaComponent(0.15)
  shadow.shadowBlurRadius = 24
  shadow.shadowOffset = NSSize(width: 0, height: -10)
  shadow.set()
  NSColor.white.withAlphaComponent(0.23).setFill()
  NSBezierPath(
    roundedRect: NSRect(x: 248, y: 274, width: 535, height: 492), xRadius: 55, yRadius: 55
  ).fill()
  NSColor.white.withAlphaComponent(0.94).setFill()
  NSBezierPath(
    roundedRect: NSRect(x: 218, y: 239, width: 535, height: 492), xRadius: 55, yRadius: 55
  ).fill()
  NSShadow().set()
  NSColor(calibratedRed: 0.38, green: 0.28, blue: 0.72, alpha: 1).setStroke()
  let line = NSBezierPath()
  line.lineWidth = 33
  line.lineCapStyle = .round
  line.lineJoinStyle = .round
  line.move(to: NSPoint(x: 321, y: 629))
  line.line(to: NSPoint(x: 321, y: 353))
  line.line(to: NSPoint(x: 650, y: 353))
  line.stroke()
  NSColor(calibratedRed: 0.21, green: 0.68, blue: 0.59, alpha: 1).setStroke()
  let chart = NSBezierPath()
  chart.lineWidth = 38
  chart.lineCapStyle = .round
  chart.lineJoinStyle = .round
  chart.move(to: NSPoint(x: 399, y: 444))
  chart.line(to: NSPoint(x: 479, y: 523))
  chart.line(to: NSPoint(x: 544, y: 492))
  chart.line(to: NSPoint(x: 650, y: 605))
  chart.stroke()
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}
for point in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(point)x\(point)\(scale==2 ? "@2x":"").png"
    try draw(point * scale).write(
      to: URL(fileURLWithPath: destination).appendingPathComponent(name))
  }
}
