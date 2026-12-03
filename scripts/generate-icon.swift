#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func drawIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon safe inset (~10% padding on 1024px canvas)
    let inset = s * 0.098
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = bgRect.width * 0.225

    // 1. Darkroom squircle base with subtle vertical gradient
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let bgGradient = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 1.0),
            CGColor(srgbRed: 0.08, green: 0.085, blue: 0.10, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: s / 2, y: bgRect.maxY),
        end: CGPoint(x: s / 2, y: bgRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Subtle rim border on darkroom base
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.12))
    ctx.setLineWidth(max(1.0, s * 0.004))
    ctx.strokePath()
    ctx.restoreGState()

    // 2. Gallery white 4:5 portrait mat centered in icon
    let matH = bgRect.height * 0.72
    let matW = matH * 0.80 // 4:5 Instagram portrait ratio
    let matRect = CGRect(
        x: (s - matW) / 2,
        y: (s - matH) / 2,
        width: matW,
        height: matH
    )
    let matCorner = max(1.0, s * 0.022)
    let matPath = CGPath(roundedRect: matRect, cornerWidth: matCorner, cornerHeight: matCorner, transform: nil)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.045,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55)
    )
    ctx.addPath(matPath)
    ctx.setFillColor(CGColor(srgbRed: 0.975, green: 0.972, blue: 0.962, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 3. Inner photograph window inside the gallery mat
    let padX = matW * 0.10
    let padTop = matH * 0.10
    let padBottom = matH * 0.15 // classic slightly weighted bottom gallery mat
    let photoRect = CGRect(
        x: matRect.minX + padX,
        y: matRect.minY + padBottom,
        width: matRect.width - padX * 2,
        height: matRect.height - padTop - padBottom
    )
    let photoCorner = max(0.5, s * 0.008)
    let photoPath = CGPath(roundedRect: photoRect, cornerWidth: photoCorner, cornerHeight: photoCorner, transform: nil)

    ctx.saveGState()
    ctx.addPath(photoPath)
    ctx.clip()

    // Golden-hour twilight photographic sky gradient
    let skyGradient = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(srgbRed: 0.14, green: 0.22, blue: 0.42, alpha: 1.0),
            CGColor(srgbRed: 0.48, green: 0.34, blue: 0.46, alpha: 1.0),
            CGColor(srgbRed: 0.92, green: 0.56, blue: 0.32, alpha: 1.0),
            CGColor(srgbRed: 0.98, green: 0.80, blue: 0.48, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.45, 0.78, 1.0]
    )!
    ctx.drawLinearGradient(
        skyGradient,
        start: CGPoint(x: photoRect.midX, y: photoRect.maxY),
        end: CGPoint(x: photoRect.midX, y: photoRect.minY),
        options: []
    )

    // Warm sun disc
    let sunRadius = photoRect.width * 0.155
    let sunCenter = CGPoint(x: photoRect.minX + photoRect.width * 0.67, y: photoRect.minY + photoRect.height * 0.54)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.95, blue: 0.80, alpha: 0.95))
    ctx.fillEllipse(in: CGRect(
        x: sunCenter.x - sunRadius,
        y: sunCenter.y - sunRadius,
        width: sunRadius * 2,
        height: sunRadius * 2
    ))

    // Distant ridge silhouette
    let farRidge = CGMutablePath()
    farRidge.move(to: CGPoint(x: photoRect.minX - 2, y: photoRect.minY))
    farRidge.addLine(to: CGPoint(x: photoRect.minX - 2, y: photoRect.minY + photoRect.height * 0.36))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.28, y: photoRect.minY + photoRect.height * 0.46))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.58, y: photoRect.minY + photoRect.height * 0.32))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.84, y: photoRect.minY + photoRect.height * 0.42))
    farRidge.addLine(to: CGPoint(x: photoRect.maxX + 2, y: photoRect.minY + photoRect.height * 0.34))
    farRidge.addLine(to: CGPoint(x: photoRect.maxX + 2, y: photoRect.minY))
    farRidge.closeSubpath()
    ctx.addPath(farRidge)
    ctx.setFillColor(CGColor(srgbRed: 0.22, green: 0.19, blue: 0.28, alpha: 0.88))
    ctx.fillPath()

    // Foreground mountain peak
    let nearPeak = CGMutablePath()
    nearPeak.move(to: CGPoint(x: photoRect.minX - 2, y: photoRect.minY))
    nearPeak.addLine(to: CGPoint(x: photoRect.minX - 2, y: photoRect.minY + photoRect.height * 0.22))
    nearPeak.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.36, y: photoRect.minY + photoRect.height * 0.35))
    nearPeak.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.72, y: photoRect.minY + photoRect.height * 0.19))
    nearPeak.addLine(to: CGPoint(x: photoRect.maxX + 2, y: photoRect.minY + photoRect.height * 0.28))
    nearPeak.addLine(to: CGPoint(x: photoRect.maxX + 2, y: photoRect.minY))
    nearPeak.closeSubpath()
    ctx.addPath(nearPeak)
    ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1.0))
    ctx.fillPath()

    ctx.restoreGState()

    // Subtle crisp inner mat bevel
    ctx.saveGState()
    ctx.addPath(photoPath)
    ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.12))
    ctx.setLineWidth(max(0.5, s * 0.0025))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

func pngData(for image: CGImage) throws -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    return data as Data
}

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-path-for-AppIcon.icns>\n", stderr)
    exit(1)
}

let icnsURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: icnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)

// Standard Apple ICNS PNG-backed icon types (macOS 10.7+ / Retina)
let specs: [(ostype: String, pixels: Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

var renderedBySize: [Int: Data] = [:]
var body = Data()

for spec in specs {
    let data: Data
    if let cached = renderedBySize[spec.pixels] {
        data = cached
    } else {
        let img = drawIcon(size: spec.pixels)
        data = try pngData(for: img)
        renderedBySize[spec.pixels] = data
    }

    var chunkLen = UInt32(8 + data.count).bigEndian
    body.append(contentsOf: spec.ostype.utf8)
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(data)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
var totalLen = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: icnsURL)
print("Generated \(icnsURL.lastPathComponent) (\(icns.count / 1024) KB) at \(icnsURL.path)")
