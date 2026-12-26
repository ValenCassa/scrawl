// Generates the scribble mask and the app icon from Resources/Art/scribble-source.png.
// Run from the repo root: swift scripts/make-icons.swift
import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let art = root.appendingPathComponent("Resources/Art")

func loadPixels(_ url: URL) -> (data: [UInt8], width: Int, height: Int) {
    let image = NSImage(contentsOf: url)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (data, w, h)
}

func writePNG(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

// 1. Ink → alpha. Dark pixels become opaque black, the paper becomes transparent, edges stay antialiased.
let source = loadPixels(art.appendingPathComponent("scribble-source.png"))
var alpha = [UInt8](repeating: 0, count: source.width * source.height)
var minX = source.width, minY = source.height, maxX = 0, maxY = 0
for y in 0..<source.height {
    for x in 0..<source.width {
        let i = (y * source.width + x) * 4
        let lum = 0.299 * Double(source.data[i]) + 0.587 * Double(source.data[i + 1]) + 0.114 * Double(source.data[i + 2])
        let a = min(max((225 - lum) / (225 - 45), 0), 1)
        alpha[y * source.width + x] = UInt8(a * 255)
        if a > 0.5 {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }
}

// Crop to the stroke with a little breathing room.
let pad = 6
minX = max(minX - pad, 0); minY = max(minY - pad, 0)
maxX = min(maxX + pad, source.width - 1); maxY = min(maxY + pad, source.height - 1)
let cw = maxX - minX + 1, ch = maxY - minY + 1
var mask = [UInt8](repeating: 0, count: cw * ch * 4)
for y in 0..<ch {
    for x in 0..<cw {
        let a = alpha[(y + minY) * source.width + (x + minX)]
        mask[(y * cw + x) * 4 + 3] = a  // premultiplied black: RGB stay 0
    }
}
let maskImage = mask.withUnsafeMutableBytes { buf -> CGImage in
    CGContext(data: buf.baseAddress, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}
writePNG(maskImage, to: art.appendingPathComponent("scribble.png"))
print("scribble.png \(cw)x\(ch)")

// 2. App icon, following the macOS grid: an 824pt rounded square centered on a 1024pt canvas.
func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size) / 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)
    ctx.interpolationQuality = .high

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.968, blue: 0.96, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
        CGColor(srgbRed: 1.0, green: 1.0, blue: 0.995, alpha: 1),
        CGColor(srgbRed: 0.925, green: 0.922, blue: 0.91, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])

    // The scribble, tinted near-black.
    let targetWidth: CGFloat = 560
    let scale = targetWidth / CGFloat(cw)
    let drawRect = CGRect(x: 512 - targetWidth / 2, y: 512 - CGFloat(ch) * scale / 2, width: targetWidth, height: CGFloat(ch) * scale)
    ctx.clip(to: drawRect, mask: maskImage)
    ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.105, alpha: 1))
    ctx.fill(drawRect)
    ctx.restoreGState()

    // Hairline edge so the light icon doesn't melt into light backgrounds.
    ctx.addPath(shape)
    ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.08))
    ctx.setLineWidth(2)
    ctx.strokePath()

    return ctx.makeImage()!
}

let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    writePNG(renderIcon(size: base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(renderIcon(size: base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
writePNG(renderIcon(size: 1024), to: art.appendingPathComponent("AppIcon-1024.png"))
print("iconset written; run iconutil to build AppIcon.icns")
