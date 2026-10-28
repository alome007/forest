// Renders Forest's app icon into Forest/Assets.xcassets/AppIcon.appiconset at every size macOS needs.
//
//     swift tools/render_icon.swift
//
// Drawn with paths rather than SF Symbols, whose licence does not allow them in app icons.
import AppKit
import SwiftUI

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconSet = root.appending(path: "Forest/Assets.xcassets/AppIcon.appiconset")

let green = CGColor(srgbRed: 0.12, green: 0.36, blue: 0.27, alpha: 1)
let shadowGreen = CGColor(srgbRed: 0.08, green: 0.27, blue: 0.20, alpha: 1)
let keycapSide = CGColor(srgbRed: 0.89, green: 0.91, blue: 0.88, alpha: 1)
let keycapTop = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

/// A rounded rectangle with Apple's continuous corners, in a 1024-point design space.
func squircle(_ rect: CGRect, radius: CGFloat) -> CGPath {
    RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
}

func draw(in context: CGContext) {
    // macOS icon grid: an 824-point body centred in the 1024-point canvas.
    context.addPath(squircle(CGRect(x: 100, y: 100, width: 824, height: 824), radius: 185))
    context.setFillColor(green)
    context.fillPath()

    // A keycap seen from above: a flat shadow, the sloped sides, then the top surface set towards the back.
    let base = CGRect(x: 252, y: 262, width: 520, height: 520)
    context.addPath(squircle(base.offsetBy(dx: 0, dy: -26), radius: 112))
    context.setFillColor(shadowGreen)
    context.fillPath()
    context.addPath(squircle(base, radius: 112))
    context.setFillColor(keycapSide)
    context.fillPath()
    let top = CGRect(x: 312, y: 344, width: 400, height: 400)
    context.addPath(squircle(top, radius: 86))
    context.setFillColor(keycapTop)
    context.fillPath()

    // A leaf across the key top, pointing up and to the right.
    let size: CGFloat = 230
    let origin = CGPoint(x: top.midX - size / 2, y: top.midY - size / 2)
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * size, y: origin.y + y * size) }
    let leaf = CGMutablePath()
    leaf.move(to: point(0.06, 0.06))
    leaf.addQuadCurve(to: point(0.98, 0.98), control: point(0.02, 0.98))
    leaf.addQuadCurve(to: point(0.06, 0.06), control: point(0.98, 0.02))
    context.addPath(leaf)
    context.setFillColor(green)
    context.fillPath()

    context.setStrokeColor(keycapTop)
    context.setLineCap(.round)
    context.setLineWidth(size * 0.05)
    context.move(to: point(0.16, 0.16))
    context.addLine(to: point(0.78, 0.78))
    context.strokePath()

    context.setStrokeColor(green)
    context.setLineWidth(size * 0.07)
    context.move(to: point(0.08, 0.08))
    context.addLine(to: point(-0.06, -0.06))
    context.strokePath()
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(in: context)
    return rep.representation(using: .png, properties: [:])!
}

let entries: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
try FileManager.default.createDirectory(at: iconSet, withIntermediateDirectories: true)
var images: [[String: String]] = []
for entry in entries {
    let pixels = entry.points * entry.scale
    let name = "icon_\(entry.points)x\(entry.points)\(entry.scale == 2 ? "@2x" : "").png"
    try render(pixels: pixels).write(to: iconSet.appending(path: name))
    images.append(["idiom": "mac", "size": "\(entry.points)x\(entry.points)", "scale": "\(entry.scale)x", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: iconSet.appending(path: "Contents.json"))
try #"{"info":{"author":"xcode","version":1}}"#.write(
    to: iconSet.deletingLastPathComponent().appending(path: "Contents.json"), atomically: true, encoding: .utf8
)
print("Wrote \(entries.count) icon sizes to \(iconSet.path)")
