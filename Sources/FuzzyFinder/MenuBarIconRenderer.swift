import AppKit
import CoreGraphics
import Foundation

/// Renders FuzzyFinder's custom modified macOS Finder smiley-lens icon cleanly at 18×18 pt (@2x Retina)
/// for the macOS top Menu Bar status item.
@MainActor
public enum MenuBarIconRenderer {
    public static func makeMenuBarIcon() -> NSImage {
        let pxSize = 36 // 18pt @2x Retina
        let s = CGFloat(pxSize)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: pxSize,
            height: pxSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "FuzzyFinder") ?? NSImage()
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        let pad: CGFloat = 2.5
        let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
        let squircle = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.24, cornerHeight: rect.height * 0.24, transform: nil)

        ctx.saveGState()
        ctx.addPath(squircle)
        ctx.clip()

        // Right half: bright ice-white Finder cheek
        ctx.setFillColor(CGColor(red: 0.94, green: 0.97, blue: 1.0, alpha: 1.0))
        ctx.fill(rect)

        // Left half: vibrant Finder blue with signature nose ridge
        let leftPath = CGMutablePath()
        leftPath.move(to: CGPoint(x: rect.minX - 1, y: rect.maxY + 1))
        leftPath.addLine(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.maxY + 1))
        leftPath.addCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.45),
            control1: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.78),
            control2: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.58)
        )
        leftPath.addLine(to: CGPoint(x: rect.minX + rect.width * 0.53, y: rect.minY + rect.height * 0.43))
        leftPath.addLine(to: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY - 1))
        leftPath.addLine(to: CGPoint(x: rect.minX - 1, y: rect.minY - 1))
        leftPath.closeSubpath()

        ctx.setFillColor(CGColor(red: 0.14, green: 0.56, blue: 1.0, alpha: 1.0))
        ctx.addPath(leftPath)
        ctx.fillPath()

        let ink = CGColor(red: 0.08, green: 0.13, blue: 0.24, alpha: 0.98)

        // Left eye
        let eyeRect = CGRect(
            x: rect.minX + rect.width * 0.22,
            y: rect.minY + rect.height * 0.56,
            width: rect.width * 0.09,
            height: rect.height * 0.18
        )
        ctx.setFillColor(ink)
        ctx.addPath(CGPath(roundedRect: eyeRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
        ctx.fillPath()

        // Classic Finder smile
        let smile = CGMutablePath()
        smile.move(to: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.30))
        smile.addCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.75, y: rect.minY + rect.height * 0.31),
            control1: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY + rect.height * 0.15),
            control2: CGPoint(x: rect.minX + rect.width * 0.60, y: rect.minY + rect.height * 0.16)
        )
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(2.4)
        ctx.setLineCap(.round)
        ctx.addPath(smile)
        ctx.strokePath()

        // Right-eye magnifying monocle lens + handle
        let center = CGPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.64)
        let r = rect.width * 0.17
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(2.2)
        ctx.move(to: CGPoint(x: center.x + r * 0.72, y: center.y - r * 0.72))
        ctx.addLine(to: CGPoint(x: center.x + r * 1.45, y: center.y - r * 1.45))
        ctx.strokePath()

        let lensRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        ctx.setFillColor(CGColor(red: 0.78, green: 0.93, blue: 1.0, alpha: 0.96))
        ctx.fillEllipse(in: lensRect)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: lensRect)

        // Small blue pupil inside lens
        let pupilR: CGFloat = 1.6
        ctx.setFillColor(CGColor(red: 0.10, green: 0.38, blue: 0.90, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: center.x - pupilR, y: center.y - pupilR, width: pupilR * 2, height: pupilR * 2))

        ctx.restoreGState()

        // Crisp border so it pops cleanly on both Dark and Light macOS menu bars
        ctx.setStrokeColor(CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.25))
        ctx.setLineWidth(1.0)
        ctx.addPath(squircle)
        ctx.strokePath()

        guard let cgImage = ctx.makeImage() else {
            return NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "FuzzyFinder") ?? NSImage()
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: 18, height: 18))
        image.isTemplate = false
        return image
    }
}
