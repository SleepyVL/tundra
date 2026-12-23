import AppKit
import CoreGraphics
import Foundation

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outputDir = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: ".")

func point(_ distance: CGFloat, _ angle: CGFloat) -> CGPoint
{
    CGPoint(x: cos(angle) * distance, y: sin(angle) * distance)
}

func blade(from hub: CGFloat, to tip: CGFloat) -> CGPath
{
    let sweep: CGFloat = 0.62
    let root: CGFloat = 0.30
    let width: CGFloat = 0.40
    let middle = (hub + tip) * 0.55
    let path = CGMutablePath()
    path.move(to: point(hub, 0))
    path.addQuadCurve(to: point(tip, sweep), control: point(middle, 0.05))
    path.addArc(center: .zero, radius: tip, startAngle: sweep, endAngle: sweep + width, clockwise: false)
    path.addQuadCurve(to: point(hub, root), control: point(middle, 0.05 + width))
    path.closeSubpath()
    return path
}

func draw(size: Int) -> Data?
{
    let side = CGFloat(size)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else
    {
        return nil
    }

    let inset = side * 0.09
    let tile = CGRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
    let radius = tile.width * 0.225
    context.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    let air = CGGradient(colorsSpace: space,
                         colors: [CGColor(red: 0.36, green: 0.80, blue: 0.80, alpha: 1),
                                  CGColor(red: 0.04, green: 0.36, blue: 0.48, alpha: 1)] as CFArray,
                         locations: [0, 1])!
    context.drawLinearGradient(air, start: CGPoint(x: side / 2, y: tile.maxY), end: CGPoint(x: side / 2, y: tile.minY), options: [])

    let count = 9
    let tip = tile.width * 0.33
    let hub = tile.width * 0.10
    context.translateBy(x: side / 2, y: side / 2)
    let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.setFillColor(white)
    for number in 0..<count
    {
        context.saveGState()
        context.rotate(by: CGFloat(number) * 2 * .pi / CGFloat(count))
        context.addPath(blade(from: hub * 0.9, to: tip))
        context.fillPath()
        context.restoreGState()
    }
    context.fillEllipse(in: CGRect(x: -hub, y: -hub, width: hub * 2, height: hub * 2))
    let ring = tip + tile.width * 0.055
    context.setStrokeColor(white)
    context.setLineWidth(tile.width * 0.028)
    context.strokeEllipse(in: CGRect(x: -ring, y: -ring, width: ring * 2, height: ring * 2))

    guard let image = context.makeImage() else
    {
        return nil
    }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
}

for size in sizes
{
    guard let data = draw(size: size) else
    {
        continue
    }
    let half = size / 2
    try? data.write(to: outputDir.appendingPathComponent("icon_\(size)x\(size).png"))
    if sizes.contains(half)
    {
        try? data.write(to: outputDir.appendingPathComponent("icon_\(half)x\(half)@2x.png"))
    }
}
print("icons written to \(outputDir.path)")
