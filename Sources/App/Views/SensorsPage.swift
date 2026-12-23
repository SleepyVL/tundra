import SwiftUI

struct SensorsPage: View
{
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View
    {
        Form
        {
            if let problem = model.problem
            {
                Section { ProblemView(problem: problem) }
            }
            else if let status = model.status
            {
                let values = Dictionary(status.sensors.map { ($0.id, $0.celsius) }, uniquingKeysWith: { first, _ in first })
                if values.isEmpty
                {
                    Text("This Mac has none of the sensors Tundra knows.")
                        .foregroundStyle(.secondary)
                }
                ForEach(SensorGroup.allCases, id: \.self)
                { group in
                    let sensors = Sensor.all.filter { $0.group == group && values[$0.id] != nil }
                    if !sensors.isEmpty
                    {
                        Section(group.rawValue)
                        {
                            ForEach(sensors)
                            { sensor in
                                row(sensor, celsius: values[sensor.id])
                            }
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

    private func row(_ sensor: Sensor, celsius: Double?) -> some View
    {
        LabeledContent(sensor.name)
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
