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
            print(Tundra.helperVersion)
            exit(0)
        }
        if options.check
        {
            checkAndLeave(options)
        }
        if options.giveBack
        {
            giveBackAndLeave()
        }
        run(options)
    }

    private static func checkAndLeave(_ options: HelperOptions) -> Never
    {
        do
        {
            let check = Check(options.simulate ? try PretendSMC(options.simulatedMac).asMac() : try MacFans.thisMac())
            print(check.text)
            exit(check.isFine ? 0 : 1)
        }
        catch
        {
            print((error as? HardwareError)?.text ?? "The SMC did not answer.")
            exit(1)
        }
    }

    private static func giveBackAndLeave() -> Never
    {
        do
        {
            let switches = FanSwitches(smc: try SMCConnection(), isRoot: geteuid() == 0)
            if switches.fanCount == 0 && switches.problem == nil
            {
                print("This Mac has no fan, so there is nothing to give back.")
                exit(0)
            }
            guard switches.mayGiveBack else
            {
                print(switches.isRoot ? "Tundra does not know how the fans of this Mac are switched." : MacFans.notRoot)
                exit(1)
            }
            let isBack = HelperService.giveBack(switches)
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
        let hardware: MacFans
        var opened: FanSwitches?
        var afterRound: () -> Void = {}
        do
        {
            if options.simulate
            {
                let smc = PretendSMC(options.simulatedMac)
                smc.advance(to: HelperService.now)
                if let path = options.statePath
                {
                    afterRound = { StateFile.write(smc, to: path) }
                }
                hardware = try smc.asMac(givesBackFirst: true)
                if options.simulateHeat
                {
                    smc.fixedTemperatures[Sensor.hottestCore.id] = hardware.abilities.heat.hot + 2
                }
            }
            else
            {
                let switches = FanSwitches(smc: try SMCConnection(), isRoot: geteuid() == 0)
                opened = switches
                hardware = try MacFans(switches: switches, model: MacFans.model,
                                       hasBattery: { Battery.isPresent(waitingUpTo: 5) }, givesBackFirst: true)
            }
        }
        catch
        {
            Log.note((error as? HardwareError)?.text ?? "The SMC did not answer.")
            if let opened, opened.mayGiveBack
            {
                Log.note(HelperService.giveBack(opened) ? "the fans are with macOS" : "the fans could NOT be given back")
            }
            exit(1)
        }

        let controller = FanController(hardware: hardware, version: Tundra.helperVersion, otherFanApp: OtherFanApps.running)
        let service = HelperService(controller: controller, file: SettingsFile(path: options.settingsPath), afterRound: afterRound)
        service.listenForSignals()
        service.prepare()
        if let problem = hardware.sensorProblem
        {
            service.control.sync { service.finish(code: 1, because: problem) }
        }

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
        Log.note("version \(Tundra.helperVersion) ready on \(options.socketPath)\(hardware.isSimulated ? ", with pretend fans" : "")")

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
