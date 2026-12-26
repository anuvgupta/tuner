// Draws the app icon: swift tools/make-icon.swift Sources/Assets.xcassets/AppIcon.appiconset
import AppKit

func draw(pixels: Int, mac: Bool) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // iOS icons must be opaque and square; macOS icons bring their own rounded shape and margin.
    let alpha: CGImageAlphaInfo = mac ? .premultipliedLast : .noneSkipLast
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: alpha.rawValue)!
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    if mac {
        c.translateBy(x: 100, y: 100)
        c.scaleBy(x: 824.0 / 1024, y: 824.0 / 1024)
        c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 230, cornerHeight: 230, transform: nil))
        c.clip()
    }
    let gradient = CGGradient(colorsSpace: space, colors: [color(0.10, 0.11, 0.14), color(0.21, 0.23, 0.29)] as CFArray, locations: nil)!
    c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 1024), options: [])

    let pivot = CGPoint(x: 512, y: 330)
    c.setLineCap(.round)
    func arc(_ from: CGFloat, _ to: CGFloat, _ stroke: CGColor) {
        c.setStrokeColor(stroke)
        c.setLineWidth(64)
        c.addArc(center: pivot, radius: 360, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: true)
        c.strokePath()
    }
    arc(165, 116, color(0.46, 0.49, 0.56))
    arc(64, 15, color(0.46, 0.49, 0.56))
    arc(101, 79, color(0.25, 0.85, 0.42))
    // Needle, pointing at "in tune".
    c.setStrokeColor(color(1, 1, 1))
    c.setLineWidth(44)
    c.move(to: pivot)
    c.addLine(to: CGPoint(x: 512, y: 590))
    c.strokePath()
    c.setFillColor(color(1, 1, 1))
    c.fillEllipse(in: CGRect(x: pivot.x - 62, y: pivot.y - 62, width: 124, height: 124))
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
var images: [[String: String]] = [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "ios.png"]]
try draw(pixels: 1024, mac: false).write(to: folder.appending(path: "ios.png"))
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "mac-\(points)@\(scale)x.png"
        try draw(pixels: points * scale, mac: true).write(to: folder.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appending(path: "Contents.json"))
