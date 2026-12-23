import SwiftUI

struct FanGauge: View
{
    let name: String
    let fan: FanStatus
    let beyondCeiling: Double?

    var body: some View
    {
        VStack(alignment: .leading, spacing: 5)
        {
            HStack(alignment: .firstTextBaseline)
            {
                Text(name)
                Spacer()
                Text(Format.speed(fan.speed))
                    .font(.body.weight(.semibold).monospacedDigit())
            }
            if let limits = fan.limits
            {
                SpeedBar(speed: fan.speed ?? 0, limits: limits, beyondCeiling: beyondCeiling)
                    .frame(height: 8)
                HStack
                {
                    Text(Int(limits.minimum), format: .number)
                    Spacer()
                    Text("Apple's limit \(Int(limits.maximum).formatted())")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(spoken)
    }

    private var spoken: String
    {
        guard let limits = fan.limits, let speed = fan.speed else
        {
            return "speed not available"
        }
        let past = speed > limits.maximum + 50 ? ", past Apple's limit" : ""
        return "\(Format.speed(speed))\(past), Apple's range is \(Int(limits.minimum)) to \(Int(limits.maximum))"
    }
}

struct SpeedBar: View
{
    let speed: Double
    let limits: FanLimits
    let beyondCeiling: Double?
    private let gap: CGFloat = 3

    var body: some View
    {
        GeometryReader
        { space in
            let filled = Format.share(speed, from: limits.minimum, to: limits.maximum)
            if let beyondCeiling, beyondCeiling > limits.maximum
            {
                let width = space.size.width - gap
                let normal = width * Format.share(limits.maximum, from: limits.minimum, to: beyondCeiling)
                HStack(spacing: gap)
                {
                    part(width: normal, filled: filled, colour: .accentColor)
                    part(width: width - normal, filled: Format.share(speed, from: limits.maximum, to: beyondCeiling), colour: .orange)
                }
            }
            else
            {
                part(width: space.size.width, filled: filled, colour: .accentColor)
            }
        }
        .animation(.smooth(duration: 0.6), value: speed)
    }

    private func part(width: CGFloat, filled: Double, colour: Color) -> some View
    {
        ZStack(alignment: .leading)
        {
            Rectangle().fill(.quaternary)
            Rectangle().fill(colour).frame(width: width * filled)
        }
        .frame(width: width)
        .clipShape(.capsule)
    }
}
