import AppKit
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: swift build-icns.swift <input.png> <output.iconset>\n", stderr)
    exit(1)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

guard let sourceImage = NSImage(contentsOf: inputURL) else {
    fputs("Failed to load input image at \(inputURL.path)\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    let size = CGFloat(spec.px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: spec.px,
        pixelsHigh: spec.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        exit(1)
    }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = ctx
        let canvas = NSRect(x: 0, y: 0, width: size, height: size)
        NSColor.clear.setFill()
        canvas.fill()

        // Standard macOS Big Sur+ icon inset & rounded squircle-like continuous corner
        let inset = size * 0.08
        let iconRect = canvas.insetBy(dx: inset, dy: inset)
        let cornerRadius = iconRect.width * 0.2237
        let clipPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

        ctx.cgContext.saveGState()
        clipPath.addClip()
        sourceImage.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        ctx.cgContext.restoreGState()

        // Subtle inner highlight border
        NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
        clipPath.lineWidth = max(1.0, size * 0.004)
        clipPath.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        exit(1)
    }
    try pngData.write(to: iconsetURL.appendingPathComponent(spec.name))
}

print("Generated iconset at \(iconsetURL.path)")
