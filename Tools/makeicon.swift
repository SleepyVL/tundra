import AppKit
import CoreGraphics
import Foundation

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outputDir = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: ".")

func line(_ path: CGMutablePath, from start: CGPoint, to end: CGPoint)
{
    path.move(to: start)
    path.addLine(to: end)
}

func arm(isSmall: Bool) -> CGPath
{
    let path = CGMutablePath()
    path.move(to: .zero)
    path.addCurve(to: CGPoint(x: 40, y: -292), control1: CGPoint(x: 10, y: -90), control2: CGPoint(x: 60, y: -170))
    if isSmall
    {
        line(path, from: CGPoint(x: 44, y: -180), to: CGPoint(x: -32, y: -250))
        line(path, from: CGPoint(x: 44, y: -180), to: CGPoint(x: 126, y: -216))
    }
    else
    {
        line(path, from: CGPoint(x: 36, y: -134), to: CGPoint(x: -28, y: -196))
        line(path, from: CGPoint(x: 37, y: -134), to: CGPoint(x: 116, y: -166))
        line(path, from: CGPoint(x: 50, y: -212), to: CGPoint(x: -4, y: -262))
        line(path, from: CGPoint(x: 50, y: -212), to: CGPoint(x: 112, y: -236))
    }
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

    let scale = side / 1024
    context.translateBy(x: side / 2, y: side / 2)
    context.scaleBy(x: scale, y: -scale)
    let tile = CGRect(x: -412, y: -412, width: 824, height: 824)
    context.addPath(CGPath(roundedRect: tile, cornerWidth: 188, cornerHeight: 188, transform: nil))
    context.clip()
    let night = CGGradient(colorsSpace: space,
                           colors: [CGColor(srgbRed: 0.106, green: 0.290, blue: 0.478, alpha: 1),
                                    CGColor(srgbRed: 0.039, green: 0.122, blue: 0.239, alpha: 1)] as CFArray,
                           locations: [0, 1])!
    context.drawLinearGradient(night, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])

    let isSmall = size <= 32
    context.setStrokeColor(CGColor(srgbRed: 0.918, green: 0.965, blue: 1, alpha: 1))
    context.setLineWidth(isSmall ? 54 : 38)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for _ in 0..<6
    {
        context.addPath(arm(isSmall: isSmall))
        context.strokePath()
        context.rotate(by: .pi / 3)
    }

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
