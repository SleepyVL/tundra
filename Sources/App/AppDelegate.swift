import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation
{
    private let launch: LaunchOptions
    private let model: AppModel
    private let preferences = Preferences()
    private let navigation = Navigation()
    private let updater: Updater
    private let updateDialog: UpdateDialog
    private var menuBar: MenuBarController?
    private var window: NSWindow?
    private var titles: AnyCancellable?

    init(launch: LaunchOptions)
    {
        self.launch = launch
        model = AppModel(client: HelperClient(path: launch.socketPath), reader: launch.reader)
        updater = launch.updater(preferences)
        updateDialog = UpdateDialog(updater: updater)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification)
    {
        NSApp.mainMenu = MainMenu.build(target: self)
        let menuBar = MenuBarController(model: model, preferences: preferences, updater: updater)
        { [weak self] page in
            self?.openWindow(at: page)
        }
        self.menuBar = menuBar
        model.isBeingWatched =
        { [weak self] in
            menuBar.isPanelOpen || self?.window?.isVisible == true
        }
        model.startPolling()
        updater.ask =
        { [updateDialog] release, isByHand in
            updateDialog.show(release, takingKeyboard: isByHand)
        }
        updater.start(after: launch.pretendUpdate == nil ? Updater.settlingTime : 1)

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

    @objc func checkForUpdates()
    {
        openWindow(at: .settings)
        updater.lookNow()
    }

    @objc func showOrHideSidebar()
    {
        columns?.toggleSidebar(nil)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool
    {
        guard item.action == #selector(showOrHideSidebar) else
        {
            return true
        }
        item.title = columns?.splitViewItems.first?.isCollapsed == true ? "Show Sidebar" : "Hide Sidebar"
        return columns != nil && window?.isVisible == true
    }

    private var columns: NSSplitViewController?
    {
        window?.contentView.flatMap(splitView)?.delegate as? NSSplitViewController
    }

    private func splitView(in view: NSView) -> NSSplitView?
    {
        view as? NSSplitView ?? view.subviews.lazy.compactMap(splitView).first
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
                .environmentObject(model).environmentObject(preferences).environmentObject(navigation)
                .environmentObject(updater))
            let window = NSWindow(contentViewController: content)
            window.title = (navigation.page ?? .fans).name
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            if #available(macOS 14.0, *)
            {
                content.sceneBridgingOptions = [.all]
                window.styleMask.insert(.fullSizeContentView)
            }
            else
            {
                titles = navigation.$page.sink { [weak window] in window?.title = ($0 ?? .fans).name }
            }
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
        NSApp.comeForward()
    }

    func windowWillClose(_ notification: Notification)
    {
        NSApp.setActivationPolicy(.accessory)
    }
}

extension NSApplication
{
    func comeForward()
    {
        if #available(macOS 14.0, *)
        {
            activate()
        }
        else
        {
            activate(ignoringOtherApps: true)
        }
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
            return Symbol.name("fan")
        case .sensors:
            return Symbol.name("thermometer.medium")
        case .settings:
            return "gearshape"
        }
    }
}

@MainActor
final class Navigation: ObservableObject
{
    @Published var page: MainPage? = .fans
}
