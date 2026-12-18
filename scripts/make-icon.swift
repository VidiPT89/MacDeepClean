#!/usr/bin/env swift
// Builds the app icon from docs/MacDeepClean_logo.jpeg.
//
// The logo is drawn on a dark backdrop with the name underneath. This script keeps the rounded
// square and the brush that sweeps out of it, makes the backdrop transparent, drops the name, and
// writes every size the asset catalog needs, plus docs/icon.png for the README.
//
// Usage: swift scripts/make-icon.swift   (from the repository root)

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let repo = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = repo.appendingPathComponent("docs/MacDeepClean_logo.jpeg")
let assets = repo.appendingPathComponent("MacDeepClean/Resources/Assets.xcassets")

guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
      let logo = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
    fatalError("Cannot read \(source.path)")
}

// Geometry of the artwork, measured on the 2048 px logo and scaled to whatever size it has.
let unit = Double(logo.width) / 2048
let frame = CGRect(x: 423 * unit, y: 339 * unit, width: 1201 * unit, height: 1176 * unit)
let frameRadius = 280 * unit
let nameTop = Int(1575 * unit)

let width = logo.width, height = logo.height
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
var pixels = [UInt8](repeating: 0, count: width * height * 4)

pixels.withUnsafeMutableBytes { buffer in
    let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: space, bitmapInfo: bitmapInfo)!
    context.draw(logo, in: CGRect(x: 0, y: 0, width: width, height: height))
}

/// True inside the rounded square, a little way in from its outer edge.
func insideFrame(_ x: Int, _ y: Int) -> Bool {
    let inset = 10 * unit
    let rect = frame.insetBy(dx: inset, dy: inset)
    let radius = frameRadius - inset
    let px = Double(x), py = Double(y)
    guard rect.contains(CGPoint(x: px, y: py)) else { return false }
    let cx = min(max(px, rect.minX + radius), rect.maxX - radius)
    let cy = min(max(py, rect.minY + radius), rect.maxY - radius)
    let dx = px - cx, dy = py - cy
    return dx * dx + dy * dy <= radius * radius
}

for y in 0..<height {
    for x in 0..<width {
        let index = (y * width + x) * 4
        let brightest = Double(max(pixels[index], pixels[index + 1], pixels[index + 2]))
        var alpha = 1.0
        if y >= nameTop {
            alpha = 0
        } else if !insideFrame(x, y) {
            // Outside the square only what glows stays: the frame edge, the brush and its sparkles.
            alpha = min(1, max(0, (brightest - 80) / 50))
        }
        pixels[index] = UInt8(Double(pixels[index]) * alpha)
        pixels[index + 1] = UInt8(Double(pixels[index + 1]) * alpha)
        pixels[index + 2] = UInt8(Double(pixels[index + 2]) * alpha)
        pixels[index + 3] = UInt8(255 * alpha)
    }
}

let cutout: CGImage = pixels.withUnsafeMutableBytes { buffer in
    CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
              space: space, bitmapInfo: bitmapInfo)!.makeImage()!
}

/// The icon at a given pixel size: the square fills the standard 824/1024 area, the brush overflows it.
func icon(_ size: Int) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: bitmapInfo)!
    context.interpolationQuality = .high
    let scale = Double(size) * (824.0 / 1024.0) / frame.width
    let centreX = frame.midX, centreY = frame.midY
    let originX = Double(size) / 2 - centreX * scale
    let originY = Double(size) / 2 - (Double(height) - centreY) * scale
    context.draw(cutout, in: CGRect(x: originX, y: originY, width: Double(width) * scale, height: Double(height) * scale))
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

func writeJSON(_ object: Any, to url: URL) {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try! data.write(to: url)
}

// App icon.
let appIcon = assets.appendingPathComponent("AppIcon.appiconset")
var entries: [[String: String]] = []
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    write(icon(points * scale), to: appIcon.appendingPathComponent(name))
    entries.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
}
writeJSON(["images": entries, "info": ["author": "xcode", "version": 1]], to: appIcon.appendingPathComponent("Contents.json"))

// The same artwork as an image the app shows on the opening screen and in About.
let logoSet = assets.appendingPathComponent("Logo.imageset")
write(icon(256), to: logoSet.appendingPathComponent("logo.png"))
write(icon(512), to: logoSet.appendingPathComponent("logo@2x.png"))
writeJSON(["images": [["idiom": "universal", "scale": "1x", "filename": "logo.png"],
                      ["idiom": "universal", "scale": "2x", "filename": "logo@2x.png"]],
           "info": ["author": "xcode", "version": 1]], to: logoSet.appendingPathComponent("Contents.json"))

writeJSON(["info": ["author": "xcode", "version": 1]], to: assets.appendingPathComponent("Contents.json"))
write(icon(512), to: repo.appendingPathComponent("docs/icon.png"))
print("Icon written to \(appIcon.path)")
