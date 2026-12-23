import SwiftUI

struct SensorsPage: View
{
    private static let mostRows = 16

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences

    var body: some View
    {
        PageForm
        {
            if let problem = model.problem
            {
                PageSection { ProblemView(problem: problem) }
            }
            else if let status = model.status
            {
                if status.fans.isEmpty
                {
                    PageSection { NoFanView() }
                }
                let sensors = status.knownSensors
                if sensors.isEmpty
                {
                    Text("This Mac has none of the sensors Tundra knows.")
                        .foregroundStyle(.secondary)
                }
                ForEach(SensorGroup.allCases, id: \.self)
                { group in
                    let members = sensors.filter { $0.group == group }
                    if !members.isEmpty
                    {
                        PageSection(group.rawValue)
                        {
                            rows(members, in: status)
                        }
                    }
                }
            }
            else
            {
                ProgressView("Looking for the helper")
            }
        }
    }

    @ViewBuilder
    private func rows(_ sensors: [Sensor], in status: HelperStatus) -> some View
    {
        let isCrowded = sensors.count > Self.mostRows
        ForEach(isCrowded ? Array(sensors.prefix(1)) : sensors)
        { sensor in
            row(sensor, celsius: status.temperature(sensor))
        }
        if isCrowded
        {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6)
            {
                ForEach(sensors.dropFirst())
                { sensor in
                    tile(sensor, celsius: status.temperature(sensor))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func tile(_ sensor: Sensor, celsius: Double?) -> some View
    {
        HStack(spacing: 4)
        {
            Text(sensor.name.split(separator: " ").last ?? "")
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(preferences.unit.text(celsius))
        }
        .font(.callout.monospacedDigit())
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
        .help(sensor.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sensor.name)
        .accessibilityValue(preferences.unit.spoken(celsius))
    }

    private func row(_ sensor: Sensor, celsius: Double?) -> some View
    {
        PageRow(sensor.name)
        {
            HStack(spacing: 12)
            {
                Capsule().fill(.quaternary)
                    .overlay(alignment: .leading)
                    {
                        Capsule().fill(.secondary)
                            .frame(width: 90 * Format.share(celsius ?? 0, from: 0, to: 105))
                    }
                    .frame(width: 90, height: 4)
                Text(preferences.unit.text(celsius))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sensor.name)
        .accessibilityValue(preferences.unit.spoken(celsius))
    }
}
