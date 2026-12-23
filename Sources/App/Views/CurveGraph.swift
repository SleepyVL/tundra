import SwiftUI

struct CurveGraph: View
{
    let curve: FanCurve
    let limits: FanLimits
    let unit: TemperatureUnit
    let temperature: Double?

    var body: some View
    {
        VStack(spacing: 4)
        {
            Canvas
            { context, size in
                draw(in: context, size: size)
            }
            .frame(height: 90)
            HStack
            {
                Text(unit.text(Limits.curveTemperatures.lowerBound))
                Spacer()
                Text(nowText)
                Spacer()
                Text(unit.text(Limits.curveTemperatures.upperBound))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Curve")
        .accessibilityValue("Slowest up to \(unit.spoken(curve.startTemperature)), Apple's limit from \(unit.spoken(curve.fullTemperature)). \(nowText)")
    }

    private var nowText: String
    {
        guard let temperature else
        {
            return "The sensor is not reading"
        }
        return "Now \(unit.text(temperature)), \(Format.speed(curve.speed(at: temperature, limits: limits))) on the line"
    }

    private func draw(in context: GraphicsContext, size: CGSize)
    {
        let range = Limits.curveTemperatures
        let edge: CGFloat = 6
        func point(_ temperature: Double, _ speed: Double) -> CGPoint
        {
            CGPoint(x: edge + (size.width - edge * 2) * Format.share(temperature, from: range.lowerBound, to: range.upperBound),
                    y: size.height - edge - (size.height - edge * 2) * Format.share(speed, from: limits.minimum, to: limits.maximum))
        }

        var line = Path()
        line.move(to: point(range.lowerBound, limits.minimum))
        line.addLine(to: point(curve.startTemperature, limits.minimum))
        line.addLine(to: point(curve.fullTemperature, limits.maximum))
        line.addLine(to: point(range.upperBound, limits.maximum))

        var area = line
        area.addLine(to: CGPoint(x: size.width - edge, y: size.height))
        area.addLine(to: CGPoint(x: edge, y: size.height))
        area.closeSubpath()
        context.fill(area, with: .color(.accentColor.opacity(0.12)))
        context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        if let temperature
        {
            let centre = point(temperature, curve.speed(at: temperature, limits: limits))
            let dot = CGRect(x: centre.x - 5, y: centre.y - 5, width: 10, height: 10)
            context.fill(Path(ellipseIn: dot), with: .color(.accentColor))
            context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 2)
        }
    }
}
