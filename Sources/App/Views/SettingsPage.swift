import ServiceManagement
import SwiftUI

struct SettingsPage: View
{
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @State private var loginItem = LoginItem()

    var body: some View
    {
        @Bindable var preferences = preferences
        Form
        {
            Section("Menu bar")
            {
                Picker("Show", selection: $preferences.menuBar)
                {
                    ForEach(MenuBarContent.allCases) { Text($0.name).tag($0) }
                }
            }
            Section("General")
            {
                Picker("Temperatures in", selection: $preferences.unit)
                {
                    ForEach(TemperatureUnit.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Open at login", isOn: Binding { loginItem.isOn } set: { loginItem.set($0) })
                if loginItem.needsApproval
                {
                    LabeledContent("macOS wants you to allow this first")
                    {
                        Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let problem = loginItem.problem
                {
                    Text(problem)
                        .foregroundStyle(.secondary)
                }
            }
            Section
            {
                if let problem = model.problem
                {
                    ProblemView(problem: problem)
                }
                else if let status = model.status
                {
                    LabeledContent("State", value: state(status))
                    LabeledContent("Version", value: status.helperVersion)
                }
            }
            header:
            {
                Text("Helper")
            }
            footer:
            {
                Text("The helper does the work, so your fan mode carries on with this app closed.")
            }
        }
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in loginItem.refresh() }
    }

    private func state(_ status: HelperStatus) -> String
    {
        if status.isSimulated
        {
            return "Running with pretend fans"
        }
        return status.canWrite ? "Running" : "Running, but can only look"
    }
}
