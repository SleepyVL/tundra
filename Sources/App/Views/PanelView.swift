import SwiftUI

struct PanelView: View
{
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    let openWindow: (MainPage) -> Void

    var body: some View
    {
        VStack(alignment: .leading, spacing: 14)
        {
            if let problem = model.problem
            {
                ProblemView(problem: problem)
            }
            else if let status = model.status
            {
                WarningList()
                VStack(spacing: 12)
                {
                    ForEach(status.fans.indices, id: \.self)
                    { index in
                        FanGauge(name: Format.fanName(index), fan: status.fans[index])
                    }
                }
                HStack(spacing: 8)
                {
                    temperature("Hottest core", .hottestCore, status)
                    temperature("Graphics card", .graphicsCard, status)
                    temperature("Battery", .battery, status)
                }
                Divider()
                ModeList(isCompact: true)
                    .padding(.horizontal, -8)
            }
            else
            {
                ProgressView("Looking for the helper")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 320)
    }

    private func temperature(_ name: String, _ sensor: Sensor, _ status: HelperStatus) -> some View
    {
        let celsius = status.temperature(sensor)
        return VStack(alignment: .leading, spacing: 1)
        {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(preferences.unit.text(celsius))
                .font(.title2.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(preferences.unit.spoken(celsius))
    }

    private var footer: some View
    {
        HStack
        {
            Button("Open Tundra") { openWindow(.fans) }
            if model.status?.isSimulated == true
            {
                Text("Pretend fans")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Settings", systemImage: "gearshape") { openWindow(.settings) }
                .labelStyle(.iconOnly)
                .help("Settings")
            Button("Quit Tundra", systemImage: "power") { NSApp.terminate(nil) }
                .labelStyle(.iconOnly)
                .help("Quit Tundra. The helper keeps your fan mode going.")
        }
    }
}
