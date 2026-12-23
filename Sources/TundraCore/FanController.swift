import Foundation

final class FanController
{
    static let roundsBeforeGivingUp = 3
    static let meddlingWindow: TimeInterval = 10
    static let meddlingCount = 3
    static let giveBackTries = 5

    enum Command: Equatable
    {
        case leaveToMacOS
        case run(Double)
    }

    private struct Fan
    {
        var reading: FanReading?
        var limits: FanLimits?
        var curveSpeed: Double?
        var missedReadings = 0
        var failedRounds = 0
        var gaveUp: Warning.Kind?
        var sent: Command?
        var isHandedOver = false
        var changedByOthers: [TimeInterval] = []

        mutating func startAgain()
        {
            curveSpeed = nil
            missedReadings = 0
            failedRounds = 0
            gaveUp = nil
        }
    }

    private let hardware: FanHardware
    private let otherFanApp: () -> String?
    private let version: String

    private(set) var settings = TundraSettings()
    private(set) var isPaused = false
    private(set) var isStopped = false
    var fileProblem: String?

    private var fans = [Fan(), Fan()]
    private var temperatures: [String: Double] = [:]
    private var heat = HeatGuard()
    private var roundsWithoutProcessor = 0
    private var lastRound: TimeInterval?
    private var otherAppName: String?

    init(hardware: FanHardware, version: String = "test", otherFanApp: @escaping () -> String? = { nil })
    {
        self.hardware = hardware
        self.version = version
        self.otherFanApp = otherFanApp
    }

    private var canWrite: Bool
    {
        hardware.readOnlyReason == nil
    }

    func start(with saved: TundraSettings)
    {
        giveBack()
        settings = (try? saved.checked()) ?? TundraSettings()
    }

    func apply(_ wanted: TundraSettings) throws
    {
        if let reason = hardware.readOnlyReason
        {
            throw HardwareError(text: reason)
        }
        guard !isStopped else
        {
            throw HardwareError(text: "The helper is stopping.")
        }
        let safe = try wanted.checked()
        for index in fans.indices
        {
            let sameJob = safe.mode == settings.mode && safe.fans[index] == settings.fans[index]
            if !sameJob || fans[index].gaveUp != nil
            {
                fans[index].startAgain()
            }
            fans[index].isHandedOver = false
        }
        settings = safe
        fileProblem = nil
    }

    func round(now: TimeInterval)
    {
        hardware.advance(to: now)
        temperatures = hardware.readTemperatures().filter { Sensor.isReal($0.value) }
        for index in fans.indices
        {
            readFan(index)
        }
        let seconds = lastRound.map { now - $0 } ?? 0
        lastRound = now

        heat.update(temperature: hottestCore, now: now)
        roundsWithoutProcessor = hottestCore == nil ? roundsWithoutProcessor + 1 : 0

        guard canWrite, !isPaused, !isStopped else
        {
            return
        }
        for index in fans.indices
        {
            if settings.mode != .automatic
            {
                fans[index].isHandedOver = false
            }
            else if fans[index].isHandedOver
            {
                fans[index].changedByOthers = []
                continue
            }
            let command = decide(index, seconds: seconds)
            noticeOthers(index, now: now)
            send(command, to: index)
        }
        otherAppName = fans.contains(where: isMeddledWith) ? otherFanApp() : nil
    }

    func prepareForSleep()
    {
        isPaused = true
        giveBack()
    }

    func wake()
    {
        isPaused = false
        heat = HeatGuard()
        roundsWithoutProcessor = 0
        lastRound = nil
        for index in fans.indices
        {
            fans[index].startAgain()
            fans[index].changedByOthers = []
        }
    }

    @discardableResult
    func stop() -> Bool
    {
        isStopped = true
        return giveBack()
    }

    @discardableResult
    func giveBack() -> Bool
    {
        guard canWrite else
        {
            return true
        }
        var allBack = true
        for index in fans.indices
        {
            var isBack = false
            for _ in 0..<Self.giveBackTries where !isBack
            {
                try? hardware.setManual(false, fan: index)
                isBack = (try? hardware.readFan(index).isManual) == false
            }
            fans[index].sent = isBack ? .leaveToMacOS : nil
            allBack = allBack && isBack
        }
        return allBack
    }

    private var hottestCore: Double?
    {
        temperatures[Sensor.hottestCore.id] ?? Sensor.cores.compactMap { temperatures[$0.id] }.max()
    }

    private var isProtecting: Bool
    {
        heat.isActive && settings.mode != .automatic && canWrite && !isPaused
    }

    private func readFan(_ index: Int)
    {
        guard let reading = try? hardware.readFan(index), reading.speed.isFinite, reading.target.isFinite else
        {
            fans[index].reading = nil
            return
        }
        fans[index].reading = reading
        if reading.limits.isSensible
        {
            fans[index].limits = reading.limits
        }
    }

    private func decide(_ index: Int, seconds: Double) -> Command
    {
        guard settings.mode != .automatic, fans[index].gaveUp != .writeFailed, let limits = fans[index].limits else
        {
            return .leaveToMacOS
        }

        var speed: Double?
        switch settings.mode
        {
        case .automatic:
            speed = nil
        case .fullBlast:
            speed = limits.maximum
        case .beyondLimit:
            speed = max(settings.beyondSpeed, limits.maximum)
        case .custom:
            speed = customSpeed(index, limits: limits, seconds: seconds)
        }

        if heat.isActive
        {
            speed = max(speed ?? 0, limits.maximum)
            if fans[index].curveSpeed != nil
            {
                fans[index].curveSpeed = limits.maximum
            }
        }

        guard let speed, speed.isFinite else
        {
            return .leaveToMacOS
        }
        if roundsWithoutProcessor >= Self.roundsBeforeGivingUp && speed < limits.maximum
        {
            return .leaveToMacOS
        }
        return .run(min(max(speed, limits.minimum), Limits.ceiling))
    }

    private func customSpeed(_ index: Int, limits: FanLimits, seconds: Double) -> Double?
    {
        let plan = settings.fans[index]
        guard plan.kind == .curve else
        {
            return plan.fixedSpeed
        }
        guard fans[index].gaveUp == nil else
        {
            return nil
        }
        if let temperature = temperatures[plan.curve.sensor]
        {
            fans[index].missedReadings = 0
            fans[index].curveSpeed = plan.curve.next(after: fans[index].curveSpeed, temperature: temperature,
                                                     seconds: seconds, limits: limits)
            return fans[index].curveSpeed
        }

        fans[index].missedReadings += 1
        if fans[index].missedReadings >= Self.roundsBeforeGivingUp
        {
            fans[index].gaveUp = .sensorLost
            fans[index].curveSpeed = nil
        }
        return fans[index].curveSpeed
    }

    private func matches(_ reading: FanReading, _ command: Command) -> Bool
    {
        switch command
        {
        case .leaveToMacOS:
            return !reading.isManual
        case .run(let speed):
            return reading.isManual && abs(reading.target - speed) < 1
        }
    }

    private func noticeOthers(_ index: Int, now: TimeInterval)
    {
        if let sent = fans[index].sent, let reading = fans[index].reading, !matches(reading, sent)
        {
            fans[index].changedByOthers.append(now)
        }
        fans[index].changedByOthers.removeAll { now - $0 >= Self.meddlingWindow }
    }

    private func isMeddledWith(_ fan: Fan) -> Bool
    {
        fan.changedByOthers.count >= Self.meddlingCount
    }

    private func send(_ command: Command, to index: Int)
    {
        let reading = fans[index].reading
        if let reading, matches(reading, command)
        {
            fans[index].sent = command
            fans[index].failedRounds = 0
            fans[index].isHandedOver = settings.mode == .automatic
            return
        }

        do
        {
            switch command
            {
            case .leaveToMacOS:
                try hardware.setManual(false, fan: index)
            case .run(let speed):
                if reading?.isManual != true
                {
                    try hardware.setManual(true, fan: index)
                }
                try hardware.setTarget(speed, fan: index)
            }
            fans[index].sent = command
            fans[index].failedRounds = reading == nil ? fans[index].failedRounds + 1 : 0
        }
        catch
        {
            fans[index].sent = nil
            fans[index].failedRounds += 1
        }

        if fans[index].failedRounds >= Self.roundsBeforeGivingUp && fans[index].gaveUp != .writeFailed
        {
            fans[index].gaveUp = .writeFailed
            fans[index].curveSpeed = nil
            fans[index].sent = nil
            try? hardware.setManual(false, fan: index)
        }
    }

    func status(secondsSinceRound: Double = 0) -> HelperStatus
    {
        HelperStatus(helperVersion: version,
                     isSimulated: hardware.isSimulated,
                     canWrite: canWrite,
                     isPaused: isPaused,
                     secondsSinceRound: secondsSinceRound,
                     settings: settings,
                     fans: fans.map
                     { fan in
                         FanStatus(speed: fan.reading.map { $0.speed.rounded() }, target: fan.reading.map { $0.target.rounded() },
                                   isManual: fan.reading?.isManual, limits: fan.limits)
                     },
                     sensors: Sensor.all.compactMap
                     { sensor in
                         temperatures[sensor.id].map { SensorValue(id: sensor.id, celsius: ($0 * 10).rounded() / 10) }
                     },
                     warnings: warnings)
    }

    private var warnings: [Warning]
    {
        var list: [Warning] = []
        if let reason = hardware.readOnlyReason
        {
            list.append(Warning(kind: .readOnly, text: reason))
        }
        if isProtecting
        {
            list.append(Warning(kind: .heatProtection, text: "The processor is very hot, so both fans are running at Apple's limit or faster until it cools."))
        }
        if roundsWithoutProcessor >= Self.roundsBeforeGivingUp && settings.mode != .automatic && canWrite
        {
            list.append(Warning(kind: .noProcessorReading, text: "The processor temperature cannot be read. Fans set below Apple's limit are with macOS until it can."))
        }
        for (index, name) in ["left", "right"].enumerated()
        {
            if fans[index].gaveUp == .sensorLost
            {
                let sensor = Sensor.find(settings.fans[index].curve.sensor)?.name ?? "The sensor"
                list.append(Warning(kind: .sensorLost, fan: index, text: "\(sensor) could not be read, so macOS is running the \(name) fan."))
            }
            else if fans[index].gaveUp == .writeFailed
            {
                list.append(Warning(kind: .writeFailed, fan: index, text: "The \(name) fan stopped responding to Tundra, so it was given back to macOS."))
            }
        }
        if fans.contains(where: isMeddledWith)
        {
            let culprit = otherAppName.map { "\($0) is" } ?? "Another program is"
            list.append(Warning(kind: .otherProgram, text: "\(culprit) also setting the fans and keeps changing them back. Quit it to let Tundra work."))
        }
        if let fileProblem
        {
            list.append(Warning(kind: .settingsFile, text: fileProblem))
        }
        return list
    }
}
