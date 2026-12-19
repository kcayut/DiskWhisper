import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let unit = CGFloat(size) / 1024
        NSGraphicsContext.current?.cgContext.scaleBy(x: unit, y: unit)
        let background = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864),
                                      xRadius: 198, yRadius: 198)
        NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.15, blue: 0.38, alpha: 1),
                   ending: NSColor(srgbRed: 0.36, green: 0.32, blue: 0.93, alpha: 1))!.draw(in: background, angle: 70)
        for (index, height) in [192, 310, 236, 398].enumerated() {
            (index == 3 ? NSColor(srgbRed: 0.31, green: 0.96, blue: 0.79, alpha: 1) : .white).setFill()
            NSBezierPath(roundedRect: NSRect(x: 248 + index * 144, y: 414, width: 96, height: height),
                         xRadius: 42, yRadius: 42).fill()
        }
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 212, y: 218, width: 600, height: 142), xRadius: 52, yRadius: 52).fill()
        NSColor.systemIndigo.setFill()
        NSBezierPath(ovalIn: NSRect(x: 668, y: 254, width: 70, height: 70)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
