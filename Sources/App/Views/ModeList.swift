import SwiftUI

struct ModeList: View
{
    @EnvironmentObject private var model: AppModel
    let isCompact: Bool

    var body: some View
    {
        VStack(spacing: 2)
        {
            ForEach(model.status?.modes ?? [], id: \.self)
            { mode in
                Button
                {
                    model.choose(mode)
                }
                label:
                {
                    row(mode)
                }
                .buttonStyle(ModeButtonStyle())
                .accessibilityLabel(mode.name)
                .accessibilityHint(mode.explanation(fanCount: model.status?.fans.count ?? 0))
                .accessibilityAddTraits(isChosen(mode) ? .isSelected : [])
            }
        }
        .disabled(!model.canChange)
    }

    private func isChosen(_ mode: FanMode) -> Bool
    {
        model.settings.mode == mode
    }

    private func row(_ mode: FanMode) -> some View
    {
        HStack(spacing: 10)
        {
            Image(systemName: mode.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(iconColour(mode))
                .frame(width: 28, height: 28)
                .background(isChosen(mode) ? AnyShapeStyle(tint(mode)) : AnyShapeStyle(.quaternary), in: .circle)
            VStack(alignment: .leading, spacing: 1)
            {
                Text(mode.name)
                if !isCompact || mode == .beyondLimit
                {
                    Text(mode.explanation(fanCount: model.status?.fans.count ?? 0))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
                .opacity(isChosen(mode) ? 1 : 0)
        }
    }

    private func tint(_ mode: FanMode) -> Color
    {
        mode == .beyondLimit ? .orange : .accentColor
    }

    private func iconColour(_ mode: FanMode) -> Color
    {
        if isChosen(mode)
        {
            return .white
        }
        return mode == .beyondLimit ? .orange : .primary
    }
}

private struct ModeButtonStyle: ButtonStyle
{
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View
    {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect(cornerRadius: 10))
            .background(.primary.opacity(shade(isPressed: configuration.isPressed)), in: .rect(cornerRadius: 10))
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
    }

    private func shade(isPressed: Bool) -> Double
    {
        guard isEnabled else
        {
            return 0
        }
        return isPressed ? 0.12 : isHovered ? 0.06 : 0
    }
}
