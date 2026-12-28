// Draws the app icon and writes Resources/AppIcon.icns. Run from the project folder:
//   swift Resources/make-icon.swift
import AppKit

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    context.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil))
    context.clip()
    context.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color(0x2A3A45), color(0x10181D)] as CFArray, locations: nil)!,
                               start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // The storage wheel, with one slice being taken out.
    let center = CGPoint(x: 500, y: 500)
    let slices: [(from: CGFloat, to: CGFloat, hex: Int, lift: CGFloat)] = [
        (8, 82, 0xFF8259, 58), (82, 178, 0x5BA3C6, 0), (178, 258, 0xE5B04C, 0), (258, 318, 0x7FB382, 0), (318, 368, 0xBF82B1, 0),
    ]
    let gap: CGFloat = 20 // Half the space between slices, the same at both ends.
    for slice in slices {
        let start = slice.from * .pi / 180, end = slice.to * .pi / 180, middle = (start + end) / 2
        let origin = CGPoint(x: center.x + cos(middle) * slice.lift, y: center.y + sin(middle) * slice.lift)
        context.addArc(center: origin, radius: 288, startAngle: start + asin(gap / 288), endAngle: end - asin(gap / 288), clockwise: false)
        context.addArc(center: origin, radius: 128, startAngle: end - asin(gap / 128), endAngle: start + asin(gap / 128), clockwise: true)
        context.closePath()
        context.setFillColor(color(slice.hex))
        context.setStrokeColor(color(slice.hex))
        context.setLineWidth(18)
        context.setLineJoin(.round)
        context.drawPath(using: .fillStroke)
    }
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let set = NSTemporaryDirectory() + "AppIcon.iconset"
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: URL(fileURLWithPath: "\(set)/icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(atPath: set)
exit(tool.terminationStatus)
