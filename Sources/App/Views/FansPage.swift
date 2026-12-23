import SwiftUI

struct FansPage: View
{
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater

    var body: some View
    {
        PageForm
        {
            if let release = updater.rules.offered
            {
                PageSection { UpdateNotice(release: release, current: updater.rules.current) }
            }
            if let problem = model.problem
            {
                PageSection { ProblemView(problem: problem) }
            }
            else if let status = model.status
            {
                if !model.warnings.isEmpty || model.refusal != nil || model.isOldHelper
                {
                    PageSection { WarningList() }
                }
                if status.fans.isEmpty
                {
                    PageSection { NoFanView() }
                    PageSection("Temperatures") { TemperatureSummary(status: status) }
                }
                else
                {
                    PageSection { FanGauges(status: status) }
                    PageSection("Mode")
                    {
                        ModeList(isCompact: false)
                            .padding(.horizontal, -8)
                    }
                }
                if model.settings.mode == .beyondLimit, let ceiling = status.beyondCeiling
                {
                    BeyondEditor(limits: status.fans.compactMap(\.limits), ceiling: ceiling)
                }
                if model.settings.mode == .custom
                {
                    ForEach(status.fans.indices, id: \.self)
                    { index in
                        PlanEditor(index: index, status: status)
                    }
                }
            }
            else
            {
                ProgressView("Looking for the helper")
            }
        }
    }
}

private struct FanGauges: View
{
    let status: HelperStatus

    var body: some View
    {
        Group
        {
            if status.fans.count <= 2
            {
                HStack(spacing: 24) { gauges }
            }
            else
            {
                VStack(spacing: 14) { gauges }
            }
        }
        .padding(.vertical, 4)
    }

    private var gauges: some View
    {
        ForEach(status.fans.indices, id: \.self)
        { index in
            FanGauge(name: FanNames.title(index, of: status.fans.count), fan: status.fans[index], beyondCeiling: status.beyondCeiling)
        }
    }
}

private struct BeyondEditor: View
{
    @EnvironmentObject private var model: AppModel
    let limits: [FanLimits]
    let ceiling: Double

    var body: some View
    {
        let lowest = min(limits.map(\.maximum).max() ?? ceiling, ceiling - 100)
        PageSection("Speed past Apple's limit", footer: footer)
        {
            SettingSlider(name: "\(FanNames.all(limits.count).startingSentence) at", range: lowest...ceiling, step: 50, text: Format.speed,
                          value: Binding { model.settings.beyondSpeed } set: { speed in model.change(after: 0.3) { $0.beyondSpeed = speed } })
                .tint(.orange)
        }
    }

    private var footer: String
    {
        "Apple stops these fans at \(limits.map { Format.speed($0.maximum) }.joined(separator: " and ")). Running faster is louder and may wear them out sooner. It stays on until you choose another mode."
    }
}

private struct PlanEditor: View
{
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    let index: Int
    let status: HelperStatus

    private var limits: FanLimits?
    {
        status.fans[index].limits
    }

    private var plan: FanPlan
    {
        model.settings.fans.indices.contains(index) ? model.settings.fans[index] : FanPlan()
    }

    var body: some View
    {
        PageSection(FanNames.title(index, of: status.fans.count))
        {
            Picker("Speed", selection: value(\.kind, delay: 0))
            {
                Text("Fixed").tag(FanPlan.Kind.fixed)
                Text("Follows a temperature").tag(FanPlan.Kind.curve)
            }
            if let limits
            {
                if plan.kind == .fixed
                {
                    fixedControls(limits)
                }
                else
                {
                    curveControls(limits)
                }
            }
        }
    }

    @ViewBuilder
    private func fixedControls(_ limits: FanLimits) -> some View
    {
        SettingSlider(name: "Always at", range: limits.minimum...max(status.beyondCeiling ?? 0, limits.maximum), step: 50, text: Format.speed, value: value(\.fixedSpeed))
        if plan.fixedSpeed > limits.maximum
        {
            Label("Past Apple's limit of \(Format.speed(limits.maximum)). Louder, and may wear the fan out sooner.",
                  systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .font(.callout)
        }
    }

    @ViewBuilder
    private func curveControls(_ limits: FanLimits) -> some View
    {
        let unit = preferences.unit
        let range = Limits.curveTemperatures
        Picker("Sensor", selection: value(\.curve.sensor, delay: 0))
        {
            ForEach(SensorGroup.allCases, id: \.self)
            { group in
                Section(group.rawValue)
                {
                    ForEach(choices.filter { $0.group == group })
                    { sensor in
                        Text(sensor.name).tag(sensor.id)
                    }
                }
            }
        }
        SettingSlider(name: "Slowest up to", range: range.lowerBound...range.upperBound - Limits.smallestCurveSpan, step: 1,
                      text: unit.text, spoken: unit.spoken, value: startTemperature)
        SettingSlider(name: "Apple's limit from", range: range.lowerBound + Limits.smallestCurveSpan...range.upperBound, step: 1,
                      text: unit.text, spoken: unit.spoken, value: fullTemperature)
        CurveGraph(curve: plan.curve, limits: limits, unit: unit,
                   temperature: status.temperature(plan.curve.sensor))
    }

    private var choices: [Sensor]
    {
        let known = status.knownSensors
        let chosen = plan.curve.sensor
        if known.contains(where: { $0.id == chosen })
        {
            return known
        }
        return known + [Sensor.intel.first { $0.id == chosen } ?? Sensor(chosen, nil, "A sensor that is not reading", .other)]
    }

    private func value<Value>(_ path: WritableKeyPath<FanPlan, Value>, delay: Double = 0.3) -> Binding<Value>
    {
        Binding { plan[keyPath: path] } set: { new in edit(delay) { $0[keyPath: path] = new } }
    }

    private var startTemperature: Binding<Double>
    {
        Binding { plan.curve.startTemperature } set:
        { new in
            edit(0.3)
            {
                $0.curve.startTemperature = new
                $0.curve.fullTemperature = max($0.curve.fullTemperature, new + Limits.smallestCurveSpan)
            }
        }
    }

    private var fullTemperature: Binding<Double>
    {
        Binding { plan.curve.fullTemperature } set:
        { new in
            edit(0.3)
            {
                $0.curve.fullTemperature = new
                $0.curve.startTemperature = min($0.curve.startTemperature, new - Limits.smallestCurveSpan)
            }
        }
    }

    private func edit(_ delay: Double, _ body: (inout FanPlan) -> Void)
    {
        model.change(after: delay)
        { settings in
            if settings.fans.indices.contains(index)
            {
                body(&settings.fans[index])
            }
        }
    }
}

struct SettingSlider: View
{
    let name: String
    let range: ClosedRange<Double>
    let step: Double
    let text: (Double) -> String
    var spoken: ((Double) -> String)?
    @Binding var value: Double

    var body: some View
    {
        PageRow(name)
        {
            HStack
            {
                Slider(value: snapped, in: range)
                    .accessibilityLabel(name)
                    .accessibilityValue((spoken ?? text)(value))
                Text(text(value))
                    .monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .frame(width: 320)
        }
    }

    private var snapped: Binding<Double>
    {
        Binding { min(max(value, range.lowerBound), range.upperBound) } set:
        { new in
            let rounded = (new / step).rounded() * step
            value = min(max(rounded, range.lowerBound), range.upperBound)
        }
    }
}
