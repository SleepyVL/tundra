import SwiftUI

struct ProblemView: View
{
    @Environment(AppModel.self) private var model
    let problem: HelperProblem

    var body: some View
    {
        VStack(alignment: .leading, spacing: 8)
        {
            Label(problem.title, systemImage: "fan.slash")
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
                try? await Task.sleep(for: .seconds(2))
                isCopied = false
            }
        }
    }
}

struct WarningList: View
{
    @Environment(AppModel.self) private var model

    var body: some View
    {
        if let refusal = model.refusal
        {
            strip(refusal, symbol: "hand.raised.fill", colour: .red, canTryAgain: false)
        }
        ForEach(model.warnings, id: \.text)
        { warning in
            strip(warning.text, symbol: symbol(warning.kind), colour: warning.kind == .heatProtection ? .red : .orange,
                  canTryAgain: warning.fan != nil)
        }
        if model.isOldHelper, let command = model.installCommand
        {
            strip("The helper is version \(model.status?.helperVersion ?? "?") and the app is \(Tundra.version). Run this in Terminal to update it:",
                  symbol: "arrow.down.circle", colour: .orange, canTryAgain: false)
            CommandBox(command: command)
        }
    }

    private func strip(_ text: String, symbol: String, colour: Color, canTryAgain: Bool) -> some View
    {
        HStack(alignment: .firstTextBaseline, spacing: 8)
        {
            Image(systemName: symbol)
                .foregroundStyle(colour)
            VStack(alignment: .leading, spacing: 6)
            {
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                if canTryAgain
                {
                    Button("Try again") { model.tryAgain() }
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(10)
        .background(colour.opacity(0.12), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }

    private func symbol(_ kind: Warning.Kind) -> String
    {
        switch kind
        {
        case .heatProtection:
            return "thermometer.high"
        case .otherProgram:
            return "arrow.triangle.2.circlepath"
        case .readOnly:
            return "lock.fill"
        default:
            return "exclamationmark.triangle.fill"
        }
    }
}
