// Deterministic RGB test target generated offline. Uses no input images.
import CoreGraphics
import Foundation
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let w = 1536
let h = 1024
let c = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, 1])!
}
func gradient(_ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    c.drawLinearGradient(
        g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
gradient(
    [rgb(0.02, 0.025, 0.05), rgb(0.06, 0.09, 0.17), rgb(0.1, 0.15, 0.22)], CGPoint(x: 0, y: 200),
    CGPoint(x: 1500, y: 1024))
let colors = [
    rgb(1, 0.21, 0.09), rgb(1, 0.48, 0.07), rgb(1, 0.85, 0.22), rgb(0.26, 0.81, 0.35),
    rgb(0, 0.79, 0.91), rgb(0.18, 0.34, 0.99), rgb(0.57, 0.23, 0.98), rgb(1, 0.13, 0.47),
]
for (i, color) in colors.enumerated() {
    let center = CGPoint(x: 124 + 184 * i, y: 681)
    c.saveGState()
    c.addEllipse(in: CGRect(x: center.x - 81, y: center.y - 81, width: 162, height: 162))
    c.clip()
    let g = CGGradient(
        colorsSpace: space, colors: [rgb(1, 1, 1), color, rgb(0.01, 0.015, 0.03)] as CFArray,
        locations: [0, 0.34, 1])!
    c.drawRadialGradient(
        g, startCenter: CGPoint(x: center.x - 30, y: center.y + 33), startRadius: 7,
        endCenter: center, endRadius: 90, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    c.setFillColor(color)
    c.fill(CGRect(x: center.x - 80, y: 417, width: 160, height: 104))
    for j in 0...4 {
        let level = CGFloat(4 - j) / 4
        c.setFillColor(rgb(0.03 + level * 0.97, 0.03 + level * 0.97, 0.03 + level * 0.97))
        let radius = CGFloat(2 + j * 2)
        c.fillEllipse(
            in: CGRect(
                x: center.x - 58 + CGFloat(j) * 27 - radius, y: 864 - radius, width: radius * 2,
                height: radius * 2))
    }
}
for i in 0..<16 {
    let level = CGFloat(i) / 15
    c.setFillColor(rgb(level, level, level))
    c.fill(CGRect(x: 44 + 91 * i, y: 221, width: 84, height: 112))
}
c.saveGState()
c.clip(to: CGRect(x: 44, y: 105, width: 1449, height: 53))
gradient([rgb(0, 0, 0), rgb(1, 1, 1)], CGPoint(x: 44, y: 105), CGPoint(x: 1493, y: 105))
c.restoreGState()
let url = URL(fileURLWithPath: ".build/Calibration.png")
let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest))
