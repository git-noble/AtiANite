import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: swift generate-icon.swift <source-image> <out-png-1024> <out-icns> [out-favicon-128]\n", stderr)
    exit(1)
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outPNGURL = URL(fileURLWithPath: CommandLine.arguments[2])
let outICNSURL = URL(fileURLWithPath: CommandLine.arguments[3])
let outFaviconURL: URL? = CommandLine.arguments.count >= 5 ? URL(fileURLWithPath: CommandLine.arguments[4]) : nil

guard let nsImage = NSImage(contentsOf: sourceURL),
      let cgSource = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Error: Could not load source image at \(sourceURL.path)\n", stderr)
    exit(1)
}

// Find the tight non-white bounding box of the artwork so any JPEG white border is stripped cleanly
func findContentBounds(in image: CGImage) -> CGRect {
    let w = image.width
    let h = image.height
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
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

    var minX = w, maxX = 0, minY = h, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            let i = y * bytesPerRow + x * 4
            let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
            // Consider anything noticeably darker than near-white background as icon content
            if r < 235 || g < 235 || b < 235 {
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
    // Slight 2% inset to eliminate any faint white anti-aliased fringe from JPEG
    let cw = CGFloat(maxX - minX)
    let ch = CGFloat(maxY - minY)
    let side = min(cw, ch)
    let inset = side * 0.02
    let cx = CGFloat(minX + maxX) / 2.0
    let cy = CGFloat(minY + maxY) / 2.0
    let finalSide = max(1, side - inset * 2)
    return CGRect(x: cx - finalSide / 2.0, y: cy - finalSide / 2.0, width: finalSide, height: finalSide)
}

func renderSquircleIcon(from cropped: CGImage, pixelSize: Int) -> CGImage {
    let size = CGFloat(pixelSize)
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: pixelSize * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // macOS HIG icon grid: 824/1024 (~80.5%) squircle centered with transparent padding
    let pad = size * 0.097
    let iconRect = CGRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
    let cornerRadius = iconRect.width * 0.2237
    let clipPath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.015), blur: size * 0.032, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(clipPath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.1, blue: 0.2, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Draw cropped artwork cleanly clipped to the macOS squircle
    ctx.saveGState()
    ctx.addPath(clipPath)
    ctx.clip()
    ctx.draw(cropped, in: iconRect)
    ctx.restoreGState()

    // Crisp subtle glass highlight border
    ctx.saveGState()
    ctx.addPath(clipPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, size * 0.004))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed encoding PNG"])
    }
    try data.write(to: url, options: .atomic)
}

let bounds = findContentBounds(in: cgSource)
guard let cropped = cgSource.cropping(to: bounds) else {
    fputs("Error: Failed cropping source image\n", stderr)
    exit(1)
}

let fm = FileManager.default
try fm.createDirectory(at: outPNGURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try fm.createDirectory(at: outICNSURL.deletingLastPathComponent(), withIntermediateDirectories: true)

// Write master 1024x1024 RGBA PNG
let master1024 = renderSquircleIcon(from: cropped, pixelSize: 1024)
try writePNG(master1024, to: outPNGURL)

if let favURL = outFaviconURL {
    try fm.createDirectory(at: favURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let fav128 = renderSquircleIcon(from: cropped, pixelSize: 128)
    try writePNG(fav128, to: favURL)
}

// Build a standard Apple multi-resolution .icns container directly (zero iconutil sandbox issues)
func pngData(from image: CGImage) throws -> Data {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed encoding PNG"])
    }
    return data
}

let icnsEntries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("icp6", 64),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var chunks = Data()
var cachedPNGBySize: [Int: Data] = [:]

for (osType, px) in icnsEntries {
    let data: Data
    if let existing = cachedPNGBySize[px] {
        data = existing
    } else {
        let img = px == 1024 ? master1024 : renderSquircleIcon(from: cropped, pixelSize: px)
        data = try pngData(from: img)
        cachedPNGBySize[px] = data
    }
    chunks.append(contentsOf: osType.utf8)
    var chunkLen = UInt32(8 + data.count).bigEndian
    withUnsafeBytes(of: &chunkLen) { chunks.append(contentsOf: $0) }
    chunks.append(data)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
var totalLen = UInt32(8 + chunks.count).bigEndian
withUnsafeBytes(of: &totalLen) { icnsData.append(contentsOf: $0) }
icnsData.append(chunks)
try icnsData.write(to: outICNSURL, options: .atomic)

print("✅ Generated RGBA AppIcon.png (1024x1024), multi-res AppIcon.icns, and favicon.png cleanly!")
