// Draws Resources/AppIcon.icns and docs/icon.png. Run it only after changing the design:
// swift scripts/draw-icon.swift
import AppKit
import SwiftUI

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let navy = color(0x3F506E), lavender = color(0xAEB8E5), muted = color(0xCED4EF), white = color(0xFFFFFF), green = color(0x70E387)

/// Two displays; only the front one has the Dock. Drawn on a 1024 pt grid, y grows downwards.
func draw(in context: CGContext, pixels: Int) {
    let small = pixels <= 32 // fewer, larger shapes where details would blur
    context.scaleBy(x: CGFloat(pixels) / 1024, y: -CGFloat(pixels) / 1024)
    context.translateBy(x: 0, y: -1024)
    func fill(_ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
        context.addPath(RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath)
        context.setFillColor(color)
        context.fillPath()
    }
    fill(CGRect(x: 100, y: 100, width: 824, height: 824), 186, navy)

    let back = small ? CGRect(x: 400, y: 220, width: 430, height: 300) : CGRect(x: 424, y: 262, width: 386, height: 270)
    let front = small ? CGRect(x: 190, y: 350, width: 560, height: 430) : CGRect(x: 214, y: 366, width: 520, height: 352)
    let gap: CGFloat = small ? 36 : 22
    fill(back, 40, lavender)
    fill(front.insetBy(dx: -gap, dy: -gap), 40 + gap, navy)
    if !small {
        fill(CGRect(x: front.midX - 34, y: front.maxY - 10, width: 68, height: 66), 4, muted)
        fill(CGRect(x: front.midX - 92, y: front.maxY + 42, width: 184, height: 26), 13, muted)
    }
    fill(front, 40, white)

    let dock = small ? CGRect(x: front.minX + 70, y: front.maxY - 200, width: front.width - 140, height: 140)
                     : CGRect(x: front.midX - 172, y: front.maxY - 134, width: 344, height: 106)
    fill(dock, small ? 40 : 32, navy)
    let tile: CGFloat = small ? 76 : 62, count = small ? 2 : 4
    let space = (dock.width - tile * CGFloat(count)) / CGFloat(count + 1)
    for i in 0..<count {
        let x = dock.minX + space + CGFloat(i) * (tile + space)
        fill(CGRect(x: x, y: dock.midY - tile / 2, width: tile, height: tile), 18, i == 0 ? green : lavender)
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(in: context, pixels: pixels)
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        if pixels == 256 { try png.write(to: root.appending(path: "docs/icon.png")) }
        try png.write(to: iconset.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Saved AppIcon.icns" : "iconutil failed")
