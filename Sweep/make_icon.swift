// Draws Sweep's app icon (black, white and gray) to a 1024px PNG.
// Usage: swift make_icon.swift out.png
import AppKit

let size = 1024
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Tile: near-black with a subtle gray gradient
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(white: 0.22, alpha: 1), ending: NSColor(white: 0.04, alpha: 1))?.draw(in: tile, angle: -90)

// Disk ring: gray track, white sweep
let center = NSPoint(x: 512, y: 490)
let track = NSBezierPath()
track.appendArc(withCenter: center, radius: 230, startAngle: 0, endAngle: 360)
track.lineWidth = 70
NSColor(white: 1, alpha: 0.22).setStroke()
track.stroke()

let sweep = NSBezierPath()
sweep.appendArc(withCenter: center, radius: 230, startAngle: 90, endAngle: -150, clockwise: true)
sweep.lineWidth = 70
sweep.lineCapStyle = .round
NSColor.white.setStroke()
sweep.stroke()

// Sparkles
func star(_ c: NSPoint, _ r: CGFloat) {
    let p = NSBezierPath()
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4
        let d = i % 2 == 0 ? r : r * 0.32
        let pt = NSPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
        if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
    }
    p.close()
    NSColor.white.setFill()
    p.fill()
}
star(NSPoint(x: 730, y: 745), 88)
star(NSPoint(x: 300, y: 245), 46)

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
