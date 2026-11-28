// Generates AppIcon.iconset for CLIPSTACK.
// Usage: MakeIcon <output.iconset directory>
// Draws each size into an explicit NSBitmapImageRep so pixel sizes are exact
// (independent of the screen's backing scale factor).

import AppKit

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
let outputURL = URL(fileURLWithPath: outputPath, isDirectory: true)

do {
    try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
} catch {
    FileHandle.standardError.write("Could not create \(outputPath): \(error)\n".data(using: .utf8)!)
    exit(1)
}

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16),
    ("icon_16x16@2x", 32),
    ("icon_32x32", 32),
    ("icon_32x32@2x", 64),
    ("icon_128x128", 128),
    ("icon_128x128@2x", 256),
    ("icon_256x256", 256),
    ("icon_256x256@2x", 512),
    ("icon_512x512", 512),
    ("icon_512x512@2x", 1024)
]

/// Superellipse ("continuous corner") path, similar to the macOS icon shape.
func squircle(in rect: NSRect, exponent n: CGFloat = 5.0) -> NSBezierPath {
    let path = NSBezierPath()
    let steps = 720
    let a = rect.width / 2
    let b = rect.height / 2
    for i in 0..<steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * CGFloat.pi
        let c = cos(t)
        let s = sin(t)
        let x = rect.midX + a * CGFloat(signOf: c, magnitudeOf: pow(abs(c), 2 / n))
        let y = rect.midY + b * CGFloat(signOf: s, magnitudeOf: pow(abs(s), 2 / n))
        let point = NSPoint(x: x, y: y)
        if i == 0 {
            path.move(to: point)
        } else {
            path.line(to: point)
        }
    }
    path.close()
    return path
}

func renderIcon(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: pixels,
                                     pixelsHigh: pixels,
                                     bitsPerSample: 8,
                                     samplesPerPixel: 4,
                                     hasAlpha: true,
                                     isPlanar: false,
                                     colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0,
                                     bitsPerPixel: 0) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true

    let size = CGFloat(pixels)
    // Apple's icon grid: the body is ~824/1024 of the canvas.
    let inset = size * (100.0 / 1024.0)
    let body = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)

    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: size, height: size).fill()

    // Soft drop shadow (only noticeable at large sizes).
    if pixels >= 128 {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
        shadow.shadowBlurRadius = size * 0.025
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.black.setFill()
        squircle(in: body).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // Black body with a very subtle top highlight.
    let shape = squircle(in: body)
    NSColor(calibratedWhite: 0.04, alpha: 1).setFill()
    shape.fill()
    if let gradient = NSGradient(starting: NSColor(calibratedWhite: 1, alpha: 0.10),
                                 ending: NSColor(calibratedWhite: 1, alpha: 0.0)) {
        gradient.draw(in: shape, angle: -90)
    }
    // Hairline edge.
    NSColor(calibratedWhite: 1, alpha: 0.08).setStroke()
    shape.lineWidth = max(1, size / 512)
    shape.stroke()

    // Three stacked white bars of decreasing opacity.
    let barWidth = body.width * 0.54
    let barHeight = body.height * 0.105
    let gap = body.height * 0.075
    let stackHeight = barHeight * 3 + gap * 2
    let x = body.midX - barWidth / 2
    var y = body.midY + stackHeight / 2 - barHeight
    let alphas: [CGFloat] = [1.0, 0.62, 0.30]
    for alpha in alphas {
        let bar = NSRect(x: x, y: y, width: barWidth, height: barHeight)
        let barPath = NSBezierPath(roundedRect: bar, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor(calibratedWhite: 1, alpha: alpha).setFill()
        barPath.fill()
        y -= barHeight + gap
    }

    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

var failures = 0
for variant in variants {
    let url = outputURL.appendingPathComponent(variant.name + ".png")
    guard let data = renderIcon(pixels: variant.pixels) else {
        failures += 1
        continue
    }
    do {
        try data.write(to: url)
    } catch {
        failures += 1
    }
}

if failures > 0 {
    FileHandle.standardError.write("MakeIcon: \(failures) icon sizes failed\n".data(using: .utf8)!)
    exit(1)
}
print("MakeIcon: wrote \(variants.count) images to \(outputPath)")
