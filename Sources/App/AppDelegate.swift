import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate
{
    private let launch: LaunchOptions
    private let model: AppModel
    private let preferences = Preferences()
    private let navigation = Navigation()
    private var menuBar: MenuBarController?
    private var window: NSWindow?

    init(launch: LaunchOptions)
    {
        self.launch = launch
        model = AppModel(client: HelperClient(path: launch.socketPath))
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification)
    {
        NSApp.mainMenu = MainMenu.build(target: self)
        let menuBar = MenuBarController(model: model, preferences: preferences)
        { [weak self] page in
            self?.openWindow(at: page)
        }
        self.menuBar = menuBar
        model.isBeingWatched =
        { [weak self] in
            menuBar.isPanelOpen || self?.window?.isVisible == true
        }
        model.startPolling()

        if launch.openPanel
        {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { menuBar.openPanel() }
        }
        else if let page = launch.openPage
        {
            openWindow(at: page)
        }
        else if preferences.isFirstLaunch()
        {
            openWindow(at: .fans)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool
    {
        openWindow(at: nil)
        return false
    }

    @objc func openSettings()
    {
        openWindow(at: .settings)
    }

    private func openWindow(at page: MainPage?)
    {
        if let page
        {
            navigation.page = page
        }
        if window == nil
        {
            let content = NSHostingController(rootView: MainView()
                .environment(model).environment(preferences).environment(navigation))
            content.sceneBridgingOptions = [.all]
            let window = NSWindow(contentViewController: content)
            window.title = (navigation.page ?? .fans).name
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 760, height: 720))
            window.contentMinSize = NSSize(width: 640, height: 420)
            window.center()
            window.setFrameAutosaveName("TundraMain")
            window.delegate = self
            self.window = window
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification)
    {
        NSApp.setActivationPolicy(.accessory)
    }
}

enum MainPage: String, CaseIterable, Identifiable
{
    case fans
    case sensors
    case settings

    var id: String { rawValue }

    var name: String
    {
        switch self
        {
        case .fans:
            return "Fans"
        case .sensors:
            return "Sensors"
        case .settings:
            return "Settings"
        }
    }

    var symbol: String
    {
        switch self
        {
        case .fans:
            return "fan"
        case .sensors:
            return "thermometer.medium"
        case .settings:
            return "gearshape"
        }
    }
}

@MainActor
@Observable
final class Navigation
{
    var page: MainPage? = .fans
}
