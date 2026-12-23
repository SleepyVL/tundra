import AppKit
import SwiftUI

struct SettingsPage: View
{
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preferences: Preferences
    @StateObject private var loginItem = LoginItem()

    var body: some View
    {
        PageForm
        {
            PageSection("Menu bar")
            {
                Picker("Show", selection: menuBar)
                {
                    ForEach(MenuBarContent.choices(hasFans: hasFans)) { Text($0.name).tag($0) }
                }
            }
            PageSection("General")
            {
                Picker("Temperatures in", selection: $preferences.unit)
                {
                    ForEach(TemperatureUnit.allCases) { Text($0.name).tag($0) }
                }
                if loginItem.canBeSet
                {
                    Toggle("Open at login", isOn: Binding { loginItem.isOn } set: { loginItem.set($0) })
                }
                else
                {
                    PageRow("Open at login") { Text("Add Tundra in System Preferences, Users & Groups, Login Items").foregroundStyle(.secondary) }
                }
                if loginItem.needsApproval
                {
                    PageRow("macOS wants you to allow this first")
                    {
                        Button("Open Login Items") { loginItem.openSystemSettings() }
                    }
                }
                if let problem = loginItem.problem
                {
                    Text(problem)
                        .foregroundStyle(.secondary)
                }
            }
            if !model.isReadingItself
            {
                PageSection("Helper", footer: "The helper does the work, so your fan mode carries on with this app closed.")
                {
                    if let problem = model.problem
                    {
                        ProblemView(problem: problem)
                    }
                    else if let status = model.status
                    {
                        PageRow("State", value: state(status))
                        PageRow("Version", value: status.helperVersion)
                    }
                }
            }
        }
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in loginItem.refresh() }
    }

    private var hasFans: Bool
    {
        model.status?.fans.isEmpty != true
    }

    private var menuBar: Binding<MenuBarContent>
    {
        Binding { preferences.menuBar.fitting(hasFans: hasFans) } set: { preferences.menuBar = $0 }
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
