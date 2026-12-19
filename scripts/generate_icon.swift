#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output.iconset> [preview_png_path]\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderModifiedFinderIcon(size: Int) -> Data? {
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
    ctx.interpolationQuality = .high

    // macOS Big Sur / Sonoma / Sequoia standard squircle frame
    let pad = s * 0.095
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle outer elevation shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: CGColor(red: 0.02, green: 0.06, blue: 0.16, alpha: 0.34)
    )
    ctx.setFillColor(CGColor(red: 0.12, green: 0.45, blue: 0.96, alpha: 1.0))
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip all face geometry cleanly inside the macOS squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // 1) Right half background: luminous Finder ice-white / cool silver-blue
    let rightColors = [
        CGColor(red: 0.85, green: 0.91, blue: 0.99, alpha: 1.0),
        CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 1.0)
    ] as CFArray
    if let rightGrad = CGGradient(colorsSpace: colorSpace, colors: rightColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            rightGrad,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    }

    // 2) Left half: classic Finder curved nose-split blue silhouette
    let leftFace = CGMutablePath()
    let bleed = s * 0.03
    let splitTopX = rect.minX + rect.width * 0.54
    let noseTipX = rect.minX + rect.width * 0.435
    let noseTipY = rect.minY + rect.height * 0.45
    let noseUnderX = rect.minX + rect.width * 0.525
    let noseUnderY = rect.minY + rect.height * 0.435
    let splitBotX = rect.minX + rect.width * 0.485

    leftFace.move(to: CGPoint(x: rect.minX - bleed, y: rect.maxY + bleed))
    leftFace.addLine(to: CGPoint(x: splitTopX, y: rect.maxY + bleed))
    leftFace.addCurve(
        to: CGPoint(x: noseTipX, y: noseTipY),
        control1: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.78),
        control2: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.58)
    )
    leftFace.addLine(to: CGPoint(x: noseUnderX, y: noseUnderY))
    leftFace.addCurve(
        to: CGPoint(x: splitBotX, y: rect.minY - bleed),
        control1: CGPoint(x: rect.minX + rect.width * 0.495, y: rect.minY + rect.height * 0.28),
        control2: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.12)
    )
    leftFace.addLine(to: CGPoint(x: rect.minX - bleed, y: rect.minY - bleed))
    leftFace.closeSubpath()

    // Soft cast shadow from the Finder nose ridge onto the white right cheek
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: s * 0.018, height: -s * 0.006),
        blur: s * 0.028,
        color: CGColor(red: 0.06, green: 0.22, blue: 0.55, alpha: 0.24)
    )
    ctx.addPath(leftFace)
    ctx.setFillColor(CGColor(red: 0.14, green: 0.52, blue: 0.98, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Vibrant Finder sky-to-cobalt gradient on the left face half
    ctx.saveGState()
    ctx.addPath(leftFace)
    ctx.clip()
    let leftColors = [
        CGColor(red: 0.09, green: 0.42, blue: 0.96, alpha: 1.0),
        CGColor(red: 0.26, green: 0.72, blue: 1.0, alpha: 1.0)
    ] as CFArray
    if let leftGrad = CGGradient(colorsSpace: colorSpace, colors: leftColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            leftGrad,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    // 3) Classic Finder left eye (vertical rounded capsule)
    let darkInk = CGColor(red: 0.09, green: 0.14, blue: 0.26, alpha: 0.95)
    let eyeW = rect.width * 0.068
    let eyeH = rect.height * 0.145
    let leftEyeRect = CGRect(
        x: rect.minX + rect.width * 0.255 - eyeW / 2,
        y: rect.minY + rect.height * 0.635 - eyeH / 2,
        width: eyeW,
        height: eyeH
    )
    ctx.setFillColor(darkInk)
    ctx.addPath(CGPath(roundedRect: leftEyeRect, cornerWidth: eyeW / 2, cornerHeight: eyeW / 2, transform: nil))
    ctx.fillPath()

    // 4) Classic Finder happy curved smile
    let smilePath = CGMutablePath()
    let smileStart = CGPoint(x: rect.minX + rect.width * 0.23, y: rect.minY + rect.height * 0.305)
    let smileEnd = CGPoint(x: rect.minX + rect.width * 0.75, y: rect.minY + rect.height * 0.315)
    smilePath.move(to: smileStart)
    smilePath.addCurve(
        to: smileEnd,
        control1: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY + rect.height * 0.165),
        control2: CGPoint(x: rect.minX + rect.width * 0.60, y: rect.minY + rect.height * 0.17)
    )
    ctx.saveGState()
    ctx.addPath(smilePath)
    ctx.setStrokeColor(darkInk)
    ctx.setLineWidth(max(2.0, rect.width * 0.056))
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // 5) FuzzyFinder twist: right eye replaced by a sleek magnifying-glass monocle lens!
    let lensCenter = CGPoint(x: rect.minX + rect.width * 0.725, y: rect.minY + rect.height * 0.635)
    let lensR = rect.width * 0.148
    let ringWidth = max(2.0, rect.width * 0.044)

    // Magnifying handle extending cleanly from the outer ring rim
    ctx.saveGState()
    ctx.setStrokeColor(darkInk)
    ctx.setLineWidth(ringWidth * 1.12)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: lensCenter.x + lensR * 0.78, y: lensCenter.y - lensR * 0.78))
    ctx.addLine(to: CGPoint(x: lensCenter.x + lensR * 1.48, y: lensCenter.y - lensR * 1.48))
    ctx.strokePath()
    ctx.restoreGState()

    // Frosted aqua-blue glass tint inside the lens
    let lensRect = CGRect(x: lensCenter.x - lensR, y: lensCenter.y - lensR, width: lensR * 2, height: lensR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: lensRect)
    ctx.clip()
    let glassColors = [
        CGColor(red: 0.72, green: 0.89, blue: 1.0, alpha: 0.92),
        CGColor(red: 0.96, green: 0.99, blue: 1.0, alpha: 0.96)
    ] as CFArray
    if let glassGrad = CGGradient(colorsSpace: colorSpace, colors: glassColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            glassGrad,
            start: CGPoint(x: lensRect.minX, y: lensRect.minY),
            end: CGPoint(x: lensRect.maxX, y: lensRect.maxY),
            options: []
        )
    }

    // Magnified right-eye pupil inside the lens
    let pupilW = eyeW * 0.92
    let pupilH = eyeH * 0.76
    let pupilRect = CGRect(
        x: lensCenter.x - pupilW / 2,
        y: lensCenter.y - pupilH / 2,
        width: pupilW,
        height: pupilH
    )
    ctx.setFillColor(CGColor(red: 0.10, green: 0.36, blue: 0.86, alpha: 0.95))
    ctx.addPath(CGPath(roundedRect: pupilRect, cornerWidth: pupilW / 2, cornerHeight: pupilW / 2, transform: nil))
    ctx.fillPath()

    // Crisp specular glass glint dot in top-left of lens
    let glintR = lensR * 0.19
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.9))
    ctx.fillEllipse(in: CGRect(
        x: lensCenter.x - lensR * 0.44 - glintR,
        y: lensCenter.y + lensR * 0.38 - glintR,
        width: glintR * 2,
        height: glintR * 2
    ))
    ctx.restoreGState()

    // Deep navy metallic lens rim
    ctx.saveGState()
    ctx.setStrokeColor(darkInk)
    ctx.setLineWidth(ringWidth)
    ctx.strokeEllipse(in: lensRect)
    ctx.restoreGState()

    // Subtle top glass rim bevel around squircle
    ctx.restoreGState() // end squircle clip
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
    ctx.setLineWidth(max(1.0, s * 0.01))
    ctx.strokePath()
    ctx.restoreGState()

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
    guard let png = renderModifiedFinderIcon(size: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}

if CommandLine.arguments.count >= 3, let preview = renderModifiedFinderIcon(size: 512) {
    let previewURL = URL(fileURLWithPath: CommandLine.arguments[2])
    try FileManager.default.createDirectory(at: previewURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try preview.write(to: previewURL)
}
