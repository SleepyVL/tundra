import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItem
{
    private(set) var status = SMAppService.mainApp.status
    private(set) var problem: String?

    var isOn: Bool
    {
        status == .enabled || status == .requiresApproval
    }

    var needsApproval: Bool
    {
        status == .requiresApproval
    }

    func set(_ on: Bool)
    {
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
        status = SMAppService.mainApp.status
    }
}
