import CoreGraphics
import Foundation
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, 1])!
}
for n in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let size = n * scale
        let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let k = CGFloat(size) / 1024
        ctx.scaleBy(x: k, y: k)
        let tile = CGPath(
            roundedRect: CGRect(x: 96, y: 96, width: 832, height: 832), cornerWidth: 185, cornerHeight: 185,
            transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(tile)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(tile)
        ctx.clip()
        let background = CGGradient(
            colorsSpace: space, colors: [color(0.22, 0.22, 0.23), color(0.025, 0.027, 0.036)] as CFArray,
            locations: [0, 1])!
        ctx.drawLinearGradient(
            background, start: CGPoint(x: 270, y: 954), end: CGPoint(x: 730, y: 95), options: [])
        ctx.translateBy(x: 512, y: 512)
        for i in 0..<6 {
            let f = CGFloat(i) / 5
            ctx.setFillColor(color(1, 0.82 - 0.55 * f, 0.47 - 0.37 * f))
            ctx.move(to: CGPoint(x: -95, y: 126))
            ctx.addLine(to: CGPoint(x: 218, y: 126))
            ctx.addArc(center: .zero, radius: 307, startAngle: 0.585, endAngle: 1.56, clockwise: false)
            ctx.closePath()
            ctx.fillPath()
            ctx.rotate(by: .pi / 3)
        }
        ctx.setFillColor(color(1, 0.89, 0.7))
        ctx.fillEllipse(in: CGRect(x: -54, y: -54, width: 108, height: 108))
        let path = ".build/AppIcon.iconset/icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        let d = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(d))
    }
}

// Encode the standard PNG representations directly for headless builds.
func block(_ tag: String, _ payload: Data) -> Data {
    var data = Data(tag.utf8)
    var bytes = UInt32(8 + payload.count).bigEndian
    withUnsafeBytes(of: &bytes) { data.append(contentsOf: $0) }
    data.append(payload)
    return data
}
var body = Data()
let icons = [
    ("icp4", 16, 1), ("icp5", 32, 1), ("icp6", 32, 2), ("ic07", 128, 1), ("ic08", 256, 1),
    ("ic09", 512, 1), ("ic10", 512, 2), ("ic11", 16, 2), ("ic12", 32, 2), ("ic13", 128, 2), ("ic14", 256, 2),
]
for (tag, n, scale) in icons {
    let path = ".build/AppIcon.iconset/icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
    body.append(block(tag, try Data(contentsOf: URL(fileURLWithPath: path))))
}
try block("icns", body).write(
    to: URL(fileURLWithPath: ".build/LumaGrain.app/Contents/Resources/AppIcon.icns"))
