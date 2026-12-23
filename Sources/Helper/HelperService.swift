import Foundation
import os.log

enum Log
{
    private static let logger = Logger(subsystem: Tundra.helperLabel, category: "helper")

    static func note(_ text: String)
    {
        logger.notice("\(text, privacy: .public)")
        FileHandle.standardError.write(Data("tundra-helper: \(text)\n".utf8))
    }
}

final class HelperService: @unchecked Sendable
{
    let control = DispatchQueue(label: "uk.stewart.tundra.control", qos: .userInteractive)

    private let controller: FanController
    private let file: SettingsFile
    private let afterRound: () -> Void
    private var timer: DispatchSourceTimer?
    private var signals: [DispatchSourceSignal] = []
    private var lastWarnings: [Warning] = []
    var beforeLeaving: () -> Void = {}

    private let lock = NSLock()
    private var latest: (status: HelperStatus, time: TimeInterval)?

    init(controller: FanController, file: SettingsFile, afterRound: @escaping () -> Void = {})
    {
        self.controller = controller
        self.file = file
        self.afterRound = afterRound
    }

    static var now: TimeInterval
    {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
    }

    func listenForSignals()
    {
        for number in [SIGTERM, SIGINT, SIGHUP]
        {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: control)
            source.setEventHandler
            { [self] in
                finish(code: 0, because: "asked to stop")
            }
            source.resume()
            signals.append(source)
        }
    }

    func prepare()
    {
        control.sync
        {
            let mac = controller.abilities
            controller.advance(to: Self.now)
            switch file.load(for: mac)
            {
            case .missing:
                controller.start(with: .standard(for: mac))
            case .damaged:
                controller.start(with: .standard(for: mac))
                controller.fileProblem = "The saved settings were damaged or made for another Mac, so Tundra started in Automatic."
            case .found(let settings):
                controller.start(with: settings)
            }
        }
    }

    func startLoop()
    {
        control.sync
        {
            runRound()
            let timer = DispatchSource.makeTimerSource(queue: control)
            timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
            timer.setEventHandler
            { [self] in
                runRound()
            }
            timer.resume()
            self.timer = timer
        }
    }

    private func runRound()
    {
        controller.round(now: Self.now)
        publish()
        afterRound()
    }

    private func publish()
    {
        let status = controller.status()
        lock.lock()
        latest = (status, Self.now)
        lock.unlock()
        for warning in status.warnings where !lastWarnings.contains(warning)
        {
            Log.note(warning.text)
        }
        lastWarnings = status.warnings
    }

    static func patiently(for seconds: Double, _ giveBack: (_ isLastTry: Bool) -> Bool) -> Bool
    {
        let deadline = now + seconds
        while !giveBack(false)
        {
            guard now < deadline else
            {
                return giveBack(true)
            }
            usleep(200_000)
        }
        return true
    }

    static func giveBack(_ switches: FanSwitches) -> Bool
    {
        guard switches.mayGiveBack else
        {
            return false
        }
        var returning = GiveBack()
        return patiently(for: GiveBack.time(for: switches))
        { isLastTry in
            switches.advance(to: now)
            return returning.attempt(on: switches, isLastTry: isLastTry) == .done
        }
    }

    private func giveBackPatiently() -> Bool
    {
        Self.patiently(for: controller.givingBackTime)
        { isLastTry in
            controller.advance(to: Self.now)
            return controller.giveBack(isLastTry: isLastTry)
        }
    }

    func prepareForSleep()
    {
        controller.prepareForSleep()
        if !giveBackPatiently()
        {
            Log.note("the fans could NOT be given back before sleep")
        }
        publish()
        afterRound()
    }

    func wake()
    {
        controller.wake()
        runRound()
    }

    func finish(code: Int32, because reason: String) -> Never
    {
        dispatchPrecondition(condition: .onQueue(control))
        timer?.cancel()
        let isBack = controller.stop() || giveBackPatiently()
        beforeLeaving()
        afterRound()
        if !controller.mayGiveBack
        {
            Log.note("\(reason), the fans were never touched")
        }
        else
        {
            Log.note(isBack ? "\(reason), the fans are with macOS" : "\(reason), but the fans could NOT be given back")
        }
        exit(isBack ? code : 1)
    }

    func answer(_ line: Data) -> Data
    {
        let reply: Reply
        do
        {
            let request = try Message.decodeRequest(line)
            if request.request == .set, let settings = request.settings
            {
                try change(to: settings)
            }
            reply = Reply(ok: true, status: currentStatus())
        }
        catch let problem as MessageProblem
        {
            reply = Reply(ok: false, error: problem.text)
        }
        catch let problem as SettingsProblem
        {
            reply = Reply(ok: false, error: problem.text)
        }
        catch let problem as HardwareError
        {
            reply = Reply(ok: false, error: problem.text)
        }
        catch
        {
            reply = Reply(ok: false, error: "The helper could not do that.")
        }
        return Self.encode(reply)
    }

    static func encode(_ reply: Reply) -> Data
    {
        (try? Message.line(reply)) ?? Data("{\"error\":\"The helper could not answer.\",\"ok\":false,\"version\":1}\n".utf8)
    }

    private func change(to settings: TundraSettings) throws
    {
        let applied = try control.sync
        {
            try controller.apply(settings)
            runRound()
            return controller.settings
        }
        do
        {
            try file.save(applied)
        }
        catch
        {
            control.sync
            {
                controller.fileProblem = "The settings are in use but could not be saved, so they will be lost at the next restart."
                publish()
            }
        }
    }

    private func currentStatus() -> HelperStatus?
    {
        lock.lock()
        let newest = latest
        lock.unlock()
        guard let (status, time) = newest else
        {
            return nil
        }
        var fresh = status
        fresh.secondsSinceRound = ((Self.now - time) * 10).rounded() / 10
        return fresh
    }
}
