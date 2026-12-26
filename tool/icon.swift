// Draws the app icon: a fingerprint with a runner left out of its ridges.
// swift tool/icon.swift tool/icon ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon.png
// runner.svg: "running" from Health Icons (healthicons.org, MIT license).
// fingerprint.svg: "fingerprint" from Google's Material Symbols (Apache License 2.0).
import AppKit

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
func canvas(_ alpha: CGImageAlphaInfo) -> CGContext {
    CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)!
}
func shape(_ name: String, _ rect: CGRect) -> CGContext {
    let c = canvas(.premultipliedLast)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    NSImage(contentsOfFile: "\(CommandLine.arguments[1])/\(name).svg")!.draw(in: rect)
    return c
}

let ridges = shape("fingerprint", full.insetBy(dx: -60, dy: -60))
ridges.setBlendMode(.sourceAtop)
ridges.setFillColor(color(0xFFC94A))
ridges.fill(full)
ridges.setBlendMode(.destinationOut)
ridges.draw(shape("runner", CGRect(x: 82, y: 72, width: 860, height: 860)).makeImage()!, in: full)

let icon = canvas(.noneSkipLast)
let glow = CGGradient(colorsSpace: space, colors: [color(0x12524A), color(0x08302C)] as CFArray, locations: [0, 1])!
let center = CGPoint(x: 512, y: 540)
icon.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 720, options: .drawsAfterEndLocation)
icon.draw(ridges.makeImage()!, in: full)
try NSBitmapImageRep(cgImage: icon.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
