#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: make-icns.swift <source-image> <output-icns> [preview-png]\n", stderr)
    exit(1)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let previewURL = CommandLine.arguments.count >= 4 ? URL(fileURLWithPath: CommandLine.arguments[3]) : nil

guard let sourceImage = NSImage(contentsOf: sourceURL),
      let sourceCG = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Error: Could not load source image at \(sourceURL.path)\n", stderr)
    exit(1)
}

/// Automatically detects the non-white bounding box of the artwork so any white studio margin
/// is cleanly trimmed before masking into a transparent macOS squircle.
func detectTightNonWhiteRect(in cgImage: CGImage) -> CGRect {
    let w = cgImage.width
    let h = cgImage.height
    let bytesPerRow = w * 4
    var pixels = [UInt8](repeating: 0, count: h * bytesPerRow)

    guard let ctx = CGContext(
        data: &pixels,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return CGRect(x: 0, y: 0, width: w, height: h)
    }

    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

    var minX = w
    var minY = h
    var maxX = 0
    var maxY = 0

    // Any pixel significantly darker than pure white (< 242 in any RGB channel) counts as artwork.
    for y in 0..<h {
        let rowOffset = y * bytesPerRow
        for x in 0..<w {
            let i = rowOffset + x * 4
            let r = pixels[i]
            let g = pixels[i + 1]
            let b = pixels[i + 2]
            let a = pixels[i + 3]
            if a > 20 && (r < 242 || g < 242 || b < 242) {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }

    guard minX < maxX && minY < maxY else {
        return CGRect(x: 0, y: 0, width: w, height: h)
    }

    // Inset slightly by ~1.2% to shave any anti-aliased white fringe along the outer edge.
    let boxW = CGFloat(maxX - minX + 1)
    let boxH = CGFloat(maxY - minY + 1)
    let trim = max(2.0, min(boxW, boxH) * 0.012)
    return CGRect(
        x: CGFloat(minX) + trim,
        y: CGFloat(minY) + trim,
        width: max(1, boxW - trim * 2),
        height: max(1, boxH - trim * 2)
    )
}

let tightRect = detectTightNonWhiteRect(in: sourceCG)
let croppedSource = sourceCG.cropping(to: tightRect) ?? sourceCG

/// Renders the trimmed artwork into a native macOS HIG squircle icon with transparent outer margin.
func renderMacIconPNG(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let cg = context.cgContext

    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // Standard macOS icon safe margin (~9% each side) + continuous squircle corner radius
    let inset = size * 0.09
    let iconRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = iconRect.width * 0.2237
    let clipPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Soft macOS icon drop shadow on larger resolutions
    if pixelSize >= 64 {
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -size * 0.014),
            blur: size * 0.028,
            color: NSColor.black.withAlphaComponent(0.30).cgColor
        )
        NSColor.black.setFill()
        clipPath.fill()
        cg.restoreGState()
    }

    cg.saveGState()
    clipPath.addClip()
    cg.draw(croppedSource, in: iconRect)
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let entries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic13", 256),
    ("ic09", 512),
    ("ic14", 512),
    ("ic10", 1024)
]

var pngCache: [Int: Data] = [:]
var body = Data()

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

for (fourCC, px) in entries {
    let pngData: Data
    if let cached = pngCache[px] {
        pngData = cached
    } else {
        guard let rendered = renderMacIconPNG(pixelSize: px) else {
            fputs("Error: Failed to render \(px)px icon\n", stderr)
            exit(1)
        }
        pngCache[px] = rendered
        pngData = rendered
    }

    body.append(contentsOf: fourCC.utf8)
    appendUInt32BE(UInt32(8 + pngData.count), to: &body)
    body.append(pngData)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try icns.write(to: outputURL)
if let previewURL, let preview512 = pngCache[512] {
    try preview512.write(to: previewURL)
}
print("Wrote valid multi-resolution ICNS (\(icns.count) bytes) to \(outputURL.path)")
