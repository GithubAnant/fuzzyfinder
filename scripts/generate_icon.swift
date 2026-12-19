#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS rounded squircle backdrop
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let gradColors = [
        CGColor(red: 0.11, green: 0.16, blue: 0.28, alpha: 1.0),
        CGColor(red: 0.18, green: 0.34, blue: 0.62, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle inner rim highlight
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.20))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    // Clean macOS folder back tab + body
    let folderX = s * 0.22
    let folderY = s * 0.26
    let folderW = s * 0.56
    let folderH = s * 0.40
    let tabPath = CGPath(
        roundedRect: CGRect(x: folderX, y: folderY + folderH * 0.72, width: folderW * 0.44, height: folderH * 0.34),
        cornerWidth: s * 0.04,
        cornerHeight: s * 0.04,
        transform: nil
    )
    ctx.setFillColor(CGColor(red: 0.38, green: 0.70, blue: 0.98, alpha: 0.95))
    ctx.addPath(tabPath)
    ctx.fillPath()

    let bodyPath = CGPath(
        roundedRect: CGRect(x: folderX, y: folderY, width: folderW, height: folderH * 0.88),
        cornerWidth: s * 0.05,
        cornerHeight: s * 0.05,
        transform: nil
    )
    ctx.setFillColor(CGColor(red: 0.46, green: 0.78, blue: 1.0, alpha: 0.98))
    ctx.addPath(bodyPath)
    ctx.fillPath()

    // Magnifying glass lens centered over the folder
    let lensCenter = CGPoint(x: s * 0.48, y: s * 0.48)
    let lensRadius = s * 0.155
    let strokeW = max(2.0, s * 0.048)

    // Handle
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 0.09, green: 0.13, blue: 0.23, alpha: 0.96))
    ctx.setLineWidth(strokeW * 1.15)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: lensCenter.x + lensRadius * 0.72, y: lensCenter.y - lensRadius * 0.72))
    ctx.addLine(to: CGPoint(x: lensCenter.x + lensRadius * 1.55, y: lensCenter.y - lensRadius * 1.55))
    ctx.strokePath()
    ctx.restoreGState()

    // Lens glass fill
    let lensRect = CGRect(
        x: lensCenter.x - lensRadius,
        y: lensCenter.y - lensRadius,
        width: lensRadius * 2,
        height: lensRadius * 2
    )
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92))
    ctx.fillEllipse(in: lensRect)

    // Lens ring
    ctx.setStrokeColor(CGColor(red: 0.09, green: 0.13, blue: 0.23, alpha: 0.96))
    ctx.setLineWidth(strokeW)
    ctx.strokeEllipse(in: lensRect)

    // Inner lens sparkle dot
    let dotR = s * 0.032
    ctx.setFillColor(CGColor(red: 0.20, green: 0.48, blue: 0.95, alpha: 0.88))
    ctx.fillEllipse(in: CGRect(
        x: lensCenter.x - lensRadius * 0.35 - dotR,
        y: lensCenter.y + lensRadius * 0.25 - dotR,
        width: dotR * 2,
        height: dotR * 2
    ))

    guard let cgImage = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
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
    guard let png = renderIcon(size: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}
