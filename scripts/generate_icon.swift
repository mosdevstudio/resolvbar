#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates ResolvBar's minimalist matte-charcoal macOS AppIcon.icns
// matching the menu bar's Apple `globe` symbol + bottom-right green status dot.
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"

let icnsEntries: [(fourCC: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func renderIconPNG(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: size,
              height: size,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }

    func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [r, g, b, a])!
    }

    // macOS HIG squircle inset
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Matte charcoal Apple dark gradient
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        col(0.09, 0.09, 0.10),
        col(0.16, 0.16, 0.18)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    }

    // Apple-style minimalist globe (outer ring, vertical meridian ellipse, equator, + upper & lower latitude parallels)
    let cx = s * 0.5
    let cy = s * 0.5
    let r = s * 0.245
    let lineW = max(1.2, s * 0.030)
    let globeRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

    ctx.saveGState()
    ctx.setStrokeColor(col(0.96, 0.96, 0.98))
    ctx.setLineWidth(lineW)

    // Inner lines clipped cleanly to the globe circle
    ctx.saveGState()
    ctx.addEllipse(in: globeRect)
    ctx.clip()

    // Central vertical meridian ellipse + center vertical axis? Apple's `globe` has 1 vertical ellipse + equator + 2 parallels
    ctx.strokeEllipse(in: CGRect(x: cx - r * 0.48, y: cy - r, width: r * 0.96, height: r * 2))

    // Equator
    ctx.move(to: CGPoint(x: cx - r, y: cy))
    ctx.addLine(to: CGPoint(x: cx + r, y: cy))
    ctx.strokePath()

    // Upper & lower curved latitude parallels (exact SF Symbol `globe` look)
    let latOffset = r * 0.50
    let latCurve = r * 0.16
    ctx.move(to: CGPoint(x: cx - r, y: cy + latOffset))
    ctx.addQuadCurve(to: CGPoint(x: cx + r, y: cy + latOffset), control: CGPoint(x: cx, y: cy + latOffset - latCurve))
    ctx.move(to: CGPoint(x: cx - r, y: cy - latOffset))
    ctx.addQuadCurve(to: CGPoint(x: cx + r, y: cy - latOffset), control: CGPoint(x: cx, y: cy - latOffset + latCurve))
    ctx.strokePath()

    ctx.restoreGState()

    // Outer globe circle
    ctx.strokeEllipse(in: globeRect)
    ctx.restoreGState()

    // Crisp Apple green active status dot in bottom-right corner (exact mirror of menu bar icon)
    let dotD = s * 0.125
    let ringD = dotD + max(2.0, s * 0.042)
    let dx = cx + r * 0.76
    let dy = cy - r * 0.76
    ctx.setFillColor(col(0.11, 0.11, 0.12))
    ctx.fillEllipse(in: CGRect(x: dx - ringD / 2, y: dy - ringD / 2, width: ringD, height: ringD))
    ctx.setFillColor(col(0.19, 0.82, 0.35))
    ctx.fillEllipse(in: CGRect(x: dx - dotD / 2, y: dy - dotD / 2, width: dotD, height: dotD))

    ctx.restoreGState()

    // Subtle hairline border
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(col(1, 1, 1, 0.12))
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    let mutableData = NSMutableData()
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(mutableData as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return mutableData as Data
}

var renderedCache: [Int: Data] = [:]
var bodyData = Data()

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var big = value.bigEndian
    withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
}

for entry in icnsEntries {
    let png: Data
    if let cached = renderedCache[entry.px] {
        png = cached
    } else if let created = renderIconPNG(size: entry.px) {
        renderedCache[entry.px] = created
        png = created
    } else {
        fputs("Failed to render \(entry.px)px icon\n", stderr)
        exit(1)
    }

    bodyData.append(contentsOf: entry.fourCC.utf8)
    appendUInt32BE(UInt32(8 + png.count), to: &bodyData)
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + bodyData.count), to: &icnsData)
icnsData.append(bodyData)

let outputURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icnsData.write(to: outputURL, options: .atomic)
print("Generated \(outputURL.path) (\(icnsData.count) bytes)")
