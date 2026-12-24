#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Generates VIXI's macOS AppIcon.icns using the standard fox emoji 🦊 inside a dark Liquid Glass squircle.
let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "Resources/AppIcon.icns"

let iconsetURL = FileManager.default.temporaryDirectory.appendingPathComponent("VIXI-FoxEmoji-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    let cg = context.cgContext

    cg.clear(CGRect(x: 0, y: 0, width: size, height: size))

    let inset = size * 0.095
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.145, green: 0.148, blue: 0.158, alpha: 1.0),
        CGColor(red: 0.055, green: 0.057, blue: 0.064, alpha: 1.0)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: size * 0.5, y: rect.maxY),
            end: CGPoint(x: size * 0.5, y: rect.minY),
            options: []
        )
    }

    let sheenColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.11),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let sheen = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            sheen,
            start: CGPoint(x: size * 0.5, y: rect.maxY),
            end: CGPoint(x: size * 0.5, y: rect.midY),
            options: []
        )
    }

    let emoji = "🦊" as NSString
    let font = NSFont.systemFont(ofSize: size * 0.52)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.42)
    shadow.shadowBlurRadius = size * 0.04
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.015)

    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .shadow: shadow
    ]
    let textSize = emoji.size(withAttributes: attrs)
    let drawOrigin = NSPoint(
        x: (size - textSize.width) / 2.0,
        y: (size - textSize.height) / 2.0 - size * 0.015
    )
    emoji.draw(at: drawOrigin, withAttributes: attrs)

    cg.restoreGState()

    cg.addPath(squircle)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    cg.setLineWidth(max(1.0, size * 0.007))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    guard let png = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}

let outputURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try proc.run()
proc.waitUntilExit()
try? FileManager.default.removeItem(at: iconsetURL)

if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
print("Generated VIXI fox emoji AppIcon.icns -> \(outputURL.path)")
