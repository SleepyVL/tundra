import Foundation
import ServiceManagement

@MainActor
final class LoginItem: ObservableObject
{
    @Published private(set) var isOn = false
    @Published private(set) var needsApproval = false
    @Published private(set) var problem: String?

    init()
    {
        refresh()
    }

    var canBeSet: Bool
    {
        if #available(macOS 13.0, *)
        {
            return true
        }
        return false
    }

    func set(_ on: Bool)
    {
        guard #available(macOS 13.0, *) else
        {
            return
        }
        problem = nil
        do
        {
            if on
            {
                try SMAppService.mainApp.register()
            }
            else
            {
                try SMAppService.mainApp.unregister()
            }
        }
        catch
        {
            problem = "macOS said no: \(error.localizedDescription)"
        }
        refresh()
    }

    func refresh()
    {
        if #available(macOS 13.0, *)
        {
            let status = SMAppService.mainApp.status
            isOn = status == .enabled || status == .requiresApproval
            needsApproval = status == .requiresApproval
        }
    }

    func openSystemSettings()
    {
        if #available(macOS 13.0, *)
        {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
