// Draws EditMouse's app icon to a 1024px PNG: a white mouse on a blue-violet tile,
// with a red "cut" mark on the side button. Usage: swift make_icon.swift out.png
import AppKit

let size = 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Tile (macOS icon grid: 824pt rounded square centred in 1024)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(calibratedRed: 0.36, green: 0.32, blue: 0.98, alpha: 1),
           ending: NSColor(calibratedRed: 0.10, green: 0.46, blue: 0.98, alpha: 1))?.draw(in: tile, angle: -90)

// Soft shadow under the mouse
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
shadow.shadowBlurRadius = 40
shadow.shadowOffset = NSSize(width: 0, height: -18)

// Mouse body
let body = NSRect(x: 352, y: 210, width: 320, height: 520)
let mouse = NSBezierPath(roundedRect: body, xRadius: 160, yRadius: 160)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.white.setFill()
mouse.fill()
NSGraphicsContext.restoreGraphicsState()

// Button split and scroll wheel
let split = NSBezierPath()
split.move(to: NSPoint(x: 512, y: 730))
split.line(to: NSPoint(x: 512, y: 560))
split.move(to: NSPoint(x: 362, y: 540))
split.line(to: NSPoint(x: 662, y: 540))
split.lineWidth = 14
NSColor(calibratedRed: 0.36, green: 0.36, blue: 0.62, alpha: 0.45).setStroke()
split.stroke()
let wheel = NSBezierPath(roundedRect: NSRect(x: 492, y: 585, width: 40, height: 95), xRadius: 20, yRadius: 20)
NSColor(calibratedRed: 0.30, green: 0.36, blue: 0.95, alpha: 1).setFill()
wheel.fill()

// Side button, cut mark
let side = NSBezierPath(roundedRect: NSRect(x: 326, y: 440, width: 44, height: 110), xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.36, alpha: 1).setFill()
side.fill()

// Timeline strip with a cut across it
let strip = NSBezierPath(roundedRect: NSRect(x: 420, y: 300, width: 184, height: 56), xRadius: 14, yRadius: 14)
NSColor(calibratedRed: 0.36, green: 0.32, blue: 0.98, alpha: 0.9).setFill()
strip.fill()
let cut = NSBezierPath()
cut.move(to: NSPoint(x: 512, y: 280))
cut.line(to: NSPoint(x: 512, y: 376))
cut.lineWidth = 12
cut.lineCapStyle = .round
NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.36, alpha: 1).setStroke()
cut.stroke()

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
