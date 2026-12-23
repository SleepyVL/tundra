import AppKit

@main
enum TundraMain
{
    static func main()
    {
        MainActor.assumeIsolated
        {
            let app = NSApplication.shared
            let delegate = AppDelegate(launch: LaunchOptions(CommandLine.arguments, ProcessInfo.processInfo.environment))
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate)
            {
                app.run()
            }
        }
    }
}
