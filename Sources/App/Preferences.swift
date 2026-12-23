import Foundation

@MainActor
final class Preferences: ObservableObject
{
    private enum Key
    {
        static let menuBar = "MenuBarContent"
        static let unit = "TemperatureUnit"
        static let hasOpened = "HasOpenedBefore"
        static let looksForUpdates = "LooksForUpdates"
        static let updates = "Updates"
    }

    private let store = UserDefaults.standard

    @Published var menuBar: MenuBarContent
    {
        didSet
        {
            store.set(menuBar.rawValue, forKey: Key.menuBar)
        }
    }

    @Published var unit: TemperatureUnit
    {
        didSet
        {
            store.set(unit.rawValue, forKey: Key.unit)
        }
    }

    init()
    {
        menuBar = store.string(forKey: Key.menuBar).flatMap(MenuBarContent.init) ?? .both
        unit = store.string(forKey: Key.unit).flatMap(TemperatureUnit.init) ?? .celsius
    }

    var looksForUpdates: Bool
    {
        store.object(forKey: Key.looksForUpdates) as? Bool ?? true
    }

    var updateMemory: UpdateMemory
    {
        store.data(forKey: Key.updates).flatMap { try? JSONDecoder().decode(UpdateMemory.self, from: $0) } ?? UpdateMemory()
    }

    func saveUpdates(isOn: Bool, memory: UpdateMemory)
    {
        store.set(isOn, forKey: Key.looksForUpdates)
        store.set(try? JSONEncoder().encode(memory), forKey: Key.updates)
    }

    func isFirstLaunch() -> Bool
    {
        defer
        {
            store.set(true, forKey: Key.hasOpened)
        }
        return !store.bool(forKey: Key.hasOpened)
    }
}
