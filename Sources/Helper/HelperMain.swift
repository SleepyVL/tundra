import Foundation

@main
enum HelperMain
{
    static func main()
    {
        let options: HelperOptions
        do
        {
            options = try HelperOptions(Array(CommandLine.arguments.dropFirst()))
        }
        catch
        {
            let text = (error as? HelperOptions.Problem)?.text ?? "Those options make no sense."
            FileHandle.standardError.write(Data("\(text)\n\(HelperOptions.usage)\n".utf8))
            exit(64)
        }

        if options.showHelp
        {
            print(HelperOptions.usage)
            exit(0)
        }
        if options.showVersion
        {
            print(Tundra.version)
            exit(0)
        }
        if options.giveBack
        {
            giveBackAndLeave()
        }
        run(options)
    }

    private static func giveBackAndLeave() -> Never
    {
        do
        {
            let fans = try MacFans()
            if let reason = fans.readOnlyReason
            {
                print(reason)
                exit(1)
            }
            let isBack = FanController(hardware: fans).giveBack()
            print(isBack ? "The fans are with macOS." : "The fans could not be given back. Restart the Mac to reset them.")
            exit(isBack ? 0 : 1)
        }
        catch
        {
            print((error as? HardwareError)?.text ?? "The SMC did not answer.")
            exit(1)
        }
    }

    private static func run(_ options: HelperOptions) -> Never
    {
        signal(SIGPIPE, SIG_IGN)
        let hardware: FanHardware
        var afterRound: () -> Void = {}
        if options.simulate
        {
            let fans = SimulatedFans()
            if options.simulateHeat
            {
                fans.fixedTemperatures[Sensor.hottestCore.id] = 97
            }
            if let path = options.statePath
            {
                afterRound = { StateFile.write(fans, to: path) }
            }
            hardware = fans
        }
        else
        {
            do
            {
                hardware = try MacFans()
            }
            catch
            {
                Log.note((error as? HardwareError)?.text ?? "The SMC did not answer.")
                exit(1)
            }
        }

        let controller = FanController(hardware: hardware, version: Tundra.version, otherFanApp: OtherFanApps.running)
        let service = HelperService(controller: controller, file: SettingsFile(path: options.settingsPath), afterRound: afterRound)
        service.listenForSignals()
        service.prepare()

        let owner = options.allowedUser ?? getuid()
        let server = SocketServer(path: options.socketPath, owner: owner, answer: service.answer)
        do
        {
            try server.open()
        }
        catch
        {
            let text = (error as? UnixSocket.Problem)?.text ?? "The socket could not be made"
            service.control.sync { service.finish(code: 1, because: text) }
        }
        service.beforeLeaving = server.removeSocket

        let power = PowerWatcher(service: service)
        if !power.start()
        {
            service.control.sync { service.finish(code: 1, because: "macOS will not say when it is about to sleep") }
        }
        service.startLoop()
        Log.note("version \(Tundra.version) ready on \(options.socketPath)\(hardware.isSimulated ? ", with pretend fans" : "")")

        Thread.detachNewThread
        {
            server.run()
            service.control.sync { service.finish(code: 1, because: "the socket broke") }
        }
        withExtendedLifetime(power)
        {
            dispatchMain()
        }
    }
}
