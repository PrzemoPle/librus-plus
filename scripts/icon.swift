// Draws the app icon: a school notebook with a bookmark for each child.
//
//   swift scripts/icon.swift Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let side = 1024
let folder = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

struct Look {
    let name: String
    /// Top and bottom of the background; nil leaves it to iOS (dark icons).
    let background: (CGColor, CGColor)?
    let cover, spine, first, second: CGColor
}

let looks = [
    Look(name: "AppIcon-1024", background: (color(0x11929A), color(0x075057)),
         cover: color(0xFFFFFF), spine: color(0xBFDFE1), first: color(0xF2A33A), second: color(0xDE6147)),
    Look(name: "AppIcon-1024-dark", background: nil,
         cover: color(0x2FA9B1), spine: color(0x17747B), first: color(0xF6B65C), second: color(0xF08A73)),
    // Tinted icons are grey: iOS puts the colour in.
    Look(name: "AppIcon-1024-tinted", background: (color(0x000000), color(0x000000)),
         cover: color(0xFFFFFF), spine: color(0xC4C4C4), first: color(0x5A5A5A), second: color(0x8A8A8A)),
]

/// Hangs from the top edge of the cover and ends in a notch.
func ribbon(at x: CGFloat, width: CGFloat, from top: CGFloat, to bottom: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: [
        CGPoint(x: x, y: top), CGPoint(x: x + width, y: top), CGPoint(x: x + width, y: bottom),
        CGPoint(x: x + width / 2, y: bottom + width * 0.42), CGPoint(x: x, y: bottom),
    ])
    path.closeSubpath()
    return path
}

for look in looks {
    // The App Store refuses a main icon with an alpha channel.
    let isOpaque = look.background != nil
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (isOpaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    if let (top, bottom) = look.background {
        let gradient = CGGradient(colorsSpace: nil, colors: [top, bottom] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: side), end: .zero, options: [])
    }

    let cover = CGRect(x: 252, y: 202, width: 520, height: 620)
    context.addPath(CGPath(roundedRect: cover, cornerWidth: 72, cornerHeight: 72, transform: nil))
    context.clip()
    context.setFillColor(look.cover)
    context.fill(cover)
    context.setFillColor(look.spine)
    context.fill(CGRect(x: cover.minX, y: cover.minY, width: 104, height: cover.height))
    for (path, fill) in [
        (ribbon(at: 432, width: 104, from: cover.maxY, to: 452), look.first),
        (ribbon(at: 592, width: 104, from: cover.maxY, to: 580), look.second),
    ] {
        context.setFillColor(fill)
        context.addPath(path)
        context.fillPath()
    }

    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: folder.appendingPathComponent("\(look.name).png"))
}
