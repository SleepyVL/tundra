import SwiftUI

struct PanelView: View
{
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater
    let openWindow: (MainPage) -> Void

    var body: some View
    {
        VStack(alignment: .leading, spacing: 14)
        {
            if let release = updater.rules.offered
            {
                UpdateNotice(release: release, current: updater.rules.current)
            }
            if let problem = model.problem
            {
                ProblemView(problem: problem)
            }
            else if let status = model.status
            {
                WarningList()
                if status.fans.isEmpty
                {
                    NoFanView()
                }
                else
                {
                    VStack(spacing: 12)
                    {
                        ForEach(status.fans.indices, id: \.self)
                        { index in
                            FanGauge(name: FanNames.title(index, of: status.fans.count), fan: status.fans[index],
                                     beyondCeiling: status.beyondCeiling)
                        }
                    }
                }
                TemperatureSummary(status: status)
                if !status.modes.isEmpty
                {
                    Divider()
                    ModeList(isCompact: true)
                        .padding(.horizontal, -8)
                }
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

    private var footer: some View
    {
        HStack
        {
            Button("Open Tundra") { openWindow(.fans) }
            if model.status?.isSimulated == true
            {
                Text(model.status?.fans.isEmpty == true ? "Pretend Mac" : "Pretend fans")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Settings", systemImage: "gearshape") { openWindow(.settings) }
                .labelStyle(.iconOnly)
                .help("Settings")
            Button("Quit Tundra", systemImage: "power") { NSApp.terminate(nil) }
                .labelStyle(.iconOnly)
                .help(model.isReadingItself ? "Quit Tundra" : "Quit Tundra. The helper keeps your fan mode going.")
        }
    }
}
