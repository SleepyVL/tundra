import AppKit

@MainActor
enum MainMenu
{
    static func build(target: AppDelegate) -> NSMenu
    {
        let bar = NSMenu()

        let app = add("Tundra", to: bar)
        app.addItem(withTitle: "About Tundra", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updates = app.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates), keyEquivalent: "")
        updates.target = target
        app.addItem(.separator())
        let settings = app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.openSettings), keyEquivalent: ",")
        settings.target = target
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Tundra", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Tundra", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = add("Edit", to: bar)
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let view = add("View", to: bar)
        let sidebar = view.addItem(withTitle: "Hide Sidebar", action: #selector(AppDelegate.showOrHideSidebar), keyEquivalent: "s")
        sidebar.keyEquivalentModifierMask = [.command, .control]
        sidebar.target = target

        let window = add("Window", to: bar)
        window.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = window
        return bar
    }

    private static func add(_ title: String, to bar: NSMenu) -> NSMenu
    {
        let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        return menu
    }
}
