import Foundation

struct LaunchOptions
{
    var socketPath = Wire.socketPath
    var openPanel = false
    var openPage: MainPage?
    var pretendMac: PretendMac?
    var pretendUpdate: String?

    init(_ arguments: [String], _ environment: [String: String])
    {
        if let path = environment["TUNDRA_SOCKET"], !path.isEmpty
        {
            socketPath = path
        }
        for (option, value) in zip(arguments, arguments.dropFirst())
        {
            if option == "--socket"
            {
                socketPath = value
            }
            else if option == "--open"
            {
                openPanel = value == "panel"
                openPage = MainPage(rawValue: value)
            }
            else if option == "--pretend"
            {
                pretendMac = PretendMac(rawValue: value)
            }
            else if option == "--pretend-update"
            {
                pretendUpdate = value
            }
        }
    }

    var reader: LocalReader?
    {
        if let pretendMac
        {
            return LocalReader { try PretendSMC(pretendMac).asMac(isRoot: false) }
        }
        return socketPath == Wire.socketPath ? LocalReader() : nil
    }

    @MainActor
    func updater(_ preferences: Preferences) -> Updater
    {
        if let pretending = pretendUpdate.flatMap(Updater.pretending)
        {
            return pretending
        }
        let current = ReleaseVersion(Tundra.version)!
        let fetcher = ReleaseFetcher(current: current)
        return Updater(rules: UpdateRules(current: current, memory: preferences.updateMemory), isOn: preferences.looksForUpdates,
                       save: preferences.saveUpdates, fetch: { await fetcher.fetch() })
    }
}
