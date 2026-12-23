import SwiftUI

struct ProblemView: View
{
    @EnvironmentObject private var model: AppModel
    let problem: HelperProblem

    var body: some View
    {
        VStack(alignment: .leading, spacing: 8)
        {
            Label(problem.title, systemImage: Symbol.name("fan.slash"))
                .font(.headline)
            if let command = model.installCommand
            {
                Text(problem.advice)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                CommandBox(command: command)
            }
            else
            {
                Text("Nothing is answering at \(model.client.path). Tundra keeps trying.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NoFanView: View
{
    var body: some View
    {
        VStack(alignment: .leading, spacing: 4)
        {
            Text("This MacBook has no fan")
                .font(.headline)
            Text("There is nothing to control, so Tundra only shows its temperatures.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TemperatureSummary: View
{
    @EnvironmentObject private var preferences: Preferences
    let status: HelperStatus

    var body: some View
    {
        HStack(spacing: 8)
        {
            reading("Hottest core", .hottestCore)
            reading(graphics == .graphicsCard ? "Graphics card" : "Graphics", graphics)
            reading("Battery", .battery)
        }
    }

    private var graphics: Sensor
    {
        [.graphicsCard, .graphicsHottest, .graphicsIntel].first { sensor in status.sensors.contains { $0.id == sensor.id } } ?? .graphicsHottest
    }

    private func reading(_ name: String, _ sensor: Sensor) -> some View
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
}

struct CommandBox: View
{
    let command: String
    @State private var isCopied = false

    var body: some View
    {
        HStack(alignment: .top)
        {
            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(isCopied ? "Copied" : "Copy the command", systemImage: isCopied ? "checkmark" : "doc.on.doc")
            {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                isCopied = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Copy the command")
        }
        .padding(8)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
        .task(id: isCopied)
        {
            if isCopied
            {
                await AppModel.pause(2)
                isCopied = false
            }
        }
    }
}

struct NoticeStrip<Actions: View>: View
{
    let text: String
    let symbol: String
    let colour: Color
    @ViewBuilder let actions: Actions

    var body: some View
    {
        HStack(alignment: .firstTextBaseline, spacing: 8)
        {
            Image(systemName: symbol)
                .foregroundStyle(colour)
            VStack(alignment: .leading, spacing: 6)
            {
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                actions
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(10)
        .background(colour.opacity(0.12), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }
}

struct UpdateNotice: View
{
    let release: Release
    let current: ReleaseVersion

    var body: some View
    {
        NoticeStrip(text: "\(UpdateWords.title(release.version)). \(UpdateWords.have(current))", symbol: "arrow.down.circle", colour: .accentColor)
        {
            Button("Download") { NSWorkspace.shared.open(release.download) }
                .controlSize(.small)
        }
    }
}

struct WarningList: View
{
    @EnvironmentObject private var model: AppModel

    var body: some View
    {
        if let refusal = model.refusal
        {
            strip(refusal, symbol: "hand.raised.fill", colour: .red, canTryAgain: false)
        }
        ForEach(model.warnings, id: \.text)
        { warning in
            strip(warning.text, symbol: symbol(warning.kind), colour: colour(warning.kind),
                  canTryAgain: warning.fan != nil)
        }
        if model.isOldHelper, let command = model.installCommand
        {
            strip("The helper is version \(model.status?.helperVersion ?? "?") and this app needs \(Tundra.helperVersion). Run this in Terminal to update it:",
                  symbol: "arrow.down.circle", colour: .orange, canTryAgain: false)
            CommandBox(command: command)
        }
    }

    private func strip(_ text: String, symbol: String, colour: Color, canTryAgain: Bool) -> some View
    {
        NoticeStrip(text: text, symbol: symbol, colour: colour)
        {
            if canTryAgain
            {
                Button("Try again") { model.tryAgain() }
                    .controlSize(.small)
            }
        }
    }

    private func colour(_ kind: Warning.Kind) -> Color
    {
        switch kind
        {
        case .waiting:
            return .secondary
        case .heatProtection:
            return .red
        default:
            return .orange
        }
    }

    private func symbol(_ kind: Warning.Kind) -> String
    {
        switch kind
        {
        case .waiting:
            return "hourglass"
        case .heatProtection:
            return Symbol.name("thermometer.high")
        case .otherProgram:
            return "arrow.triangle.2.circlepath"
        case .readOnly:
            return "lock.fill"
        default:
            return "exclamationmark.triangle.fill"
        }
    }
}
