import Foundation

@MainActor
final class Preferences: ObservableObject
{
    private enum Key
    {
        static let menuBar = "MenuBarContent"
        static let unit = "TemperatureUnit"
        static let hasOpened = "HasOpenedBefore"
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

    func isFirstLaunch() -> Bool
    {
        defer
        {
            store.set(true, forKey: Key.hasOpened)
        }
        return !store.bool(forKey: Key.hasOpened)
    }
}
