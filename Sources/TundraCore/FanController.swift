import Foundation

final class FanController
{
    static let roundsBeforeGivingUp = 3
    static let readingsForLowerLimit = 3
    static let meddlingWindow: TimeInterval = 10
    static let meddlingCount = 3
    static let longestWait: TimeInterval = 15
    static let restBeforeHoldingAgain: TimeInterval = 60
    static let mostUnheededRounds = 15

    enum Command: Equatable
    {
        case leaveToMacOS
        case run(Double)

        var isRunning: Bool
        {
            self != .leaveToMacOS
        }
    }

    private enum GaveUp: Equatable
    {
        case sensorLost
        case writeFailed
        case neverLetGo
    }

    private struct Fan
    {
        var reading: FanReading?
        var limits: FanLimits?
        var lowerLimits: FanLimits?
        var lowerReadings = 0
        var curveSpeed: Double?
        var missedReadings = 0
        var failedRounds = 0
        var gaveUp: GaveUp?
        var lostTo: String?
        var sent: Command?
        var sentEarlier: Command?
        var wasHeeded = false
        var unheededRounds = 0
        var hasOurSpeed = false
        var isHandedOver = false
        var isWaiting = false
        var changedByOthers: [TimeInterval] = []

        mutating func startAgain()
        {
            curveSpeed = nil
            missedReadings = 0
            failedRounds = 0
            unheededRounds = 0
            gaveUp = nil
            lostTo = nil
        }

        mutating func noteLimits(_ new: FanLimits)
        {
            guard new.isSensible else
            {
                lowerLimits = nil
                return
            }
            if let limits, new.maximum < limits.maximum
            {
                lowerReadings = new == lowerLimits ? lowerReadings + 1 : 1
                lowerLimits = new
                guard lowerReadings >= FanController.readingsForLowerLimit else
                {
                    return
                }
            }
            limits = new
            lowerLimits = nil
        }

        mutating func note(_ command: Command)
        {
            sentEarlier = sent
            if sent.map(\.isRunning) != command.isRunning
            {
                wasHeeded = false
            }
            sent = command
        }

        mutating func forgetWhatWasSent()
        {
            sent = nil
            sentEarlier = nil
        }
    }

    private let hardware: FanHardware
    private let mac: MacAbilities
    private let otherFanApp: () -> String?
    private let version: String

    private(set) var settings: TundraSettings
    private(set) var isPaused = false
    private(set) var isStopped = false
    var fileProblem: String?

    private var fans: [Fan]
    private var temperatures: [String: Double] = [:]
    private var seenSensors: Set<String> = []
    private var heat: HeatGuard
    private var waitingSince: TimeInterval?
    private var returning = GiveBack()
    private var isGivingBackFirst = false
    private var isGivenBack = false
    private var isHandedOverTogether = false
    private var givingBackSince: TimeInterval?
    private var roundsNotBack = 0
    private var isMacOSSlow = false
    private var roundsWithoutProcessor = 0
    private var lastRound: TimeInterval?
    private var otherAppName: String?

    init(hardware: FanHardware, version: String = "test", otherFanApp: @escaping () -> String? = { nil })
    {
        self.hardware = hardware
        mac = hardware.abilities
        settings = .standard(for: mac)
        fans = Array(repeating: Fan(), count: mac.fanCount)
        heat = HeatGuard(marks: mac.heat)
        self.version = version
        self.otherFanApp = otherFanApp
    }

    var abilities: MacAbilities
    {
        mac
    }

    var canWrite: Bool
    {
        hardware.readOnlyReason == nil
    }

    var mayGiveBack: Bool
    {
        hardware.mayGiveBack
    }

    var givingBackTime: TimeInterval
    {
        GiveBack.time(for: hardware)
    }

    func advance(to now: TimeInterval)
    {
        hardware.advance(to: now)
    }

    func start(with saved: TundraSettings)
    {
        isGivingBackFirst = !giveBack()
        settings = (try? saved.fitted(to: mac)) ?? .standard(for: mac)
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
        let safe = try wanted.checked(for: mac)
        for index in fans.indices
        {
            let sameJob = safe.mode == settings.mode && safe.fans[index] == settings.fans[index]
            if !sameJob || fans[index].gaveUp != nil
            {
                let unheeded = fans[index].gaveUp == nil ? fans[index].unheededRounds : 0
                fans[index].startAgain()
                fans[index].unheededRounds = unheeded
            }
            fans[index].isHandedOver = false
        }
        isHandedOverTogether = false
        if !isGivingBackFirst
        {
            givingBackSince = nil
        }
        settings = safe
        fileProblem = nil
    }

    func round(now: TimeInterval)
    {
        hardware.advance(to: now)
        temperatures = hardware.readTemperatures().filter { Sensor.isReal($0.value) }
        seenSensors.formUnion(temperatures.keys)
        for index in fans.indices
        {
            readFan(index)
        }
        let seconds = lastRound.map { now - $0 } ?? 0
        lastRound = now

        heat.update(temperature: hottestCore, now: now)
        roundsWithoutProcessor = hottestCore == nil ? roundsWithoutProcessor + 1 : 0

        guard !isStopped else
        {
            return
        }
        guard !isPaused else
        {
            if !isGivenBack
            {
                giveBack(mayHold: false)
            }
            return
        }
        if isGivingBackFirst
        {
            guard keepGivingBack(now: now) else
            {
                return
            }
            isGivingBackFirst = false
        }
        guard canWrite else
        {
            return
        }

        let commands = decideAll(seconds: seconds)
        if mac.movesTogether && !commands.contains(where: \.isRunning)
        {
            leaveTogether(now: now)
        }
        else
        {
            obey(commands, now: now)
        }
        otherAppName = fans.contains(where: isMeddledWith) ? otherFanApp() : nil
    }

    private func obey(_ commands: [Command], now: TimeInterval)
    {
        isHandedOverTogether = false
        for index in fans.indices
        {
            if settings.mode != .automatic && fans[index].lostTo == nil
            {
                fans[index].isHandedOver = false
            }
            else if fans[index].isHandedOver
            {
                fans[index].changedByOthers = []
                continue
            }
            checkWhatWasSent(index, now: now)
            send(commands[index], to: index)
        }
        checkWaiting(now: now)
        if mac.movesTogether
        {
            givingBackSince = nil
            roundsNotBack = 0
            if fans.contains(where: hasLostItsFan)
            {
                keepGivingBack(now: now)
            }
        }
    }

    private func leaveTogether(now: TimeInterval)
    {
        if isHandedOverTogether
        {
            return
        }
        keepGivingBack(now: now)
        guard isGivenBack else
        {
            return
        }
        isHandedOverTogether = settings.mode == .automatic || fans.contains { $0.lostTo != nil }
        for index in fans.indices
        {
            fans[index].changedByOthers = []
            if settings.mode == .automatic
            {
                fans[index].gaveUp = nil
                fans[index].lostTo = nil
            }
        }
    }

    @discardableResult
    private func keepGivingBack(now: TimeInterval) -> Bool
    {
        var since = givingBackSince ?? now
        if now - since >= Self.longestWait + Self.restBeforeHoldingAgain
        {
            since = now
        }
        let isOutOfTime = now - since >= Self.longestWait
        giveBack(isLastTry: isOutOfTime)
        givingBackSince = isGivenBack ? nil : since
        roundsNotBack = isGivenBack ? 0 : roundsNotBack + 1
        return isGivenBack || isOutOfTime
    }

    func prepareForSleep()
    {
        isPaused = true
        giveBack()
    }

    func wake()
    {
        guard isPaused else
        {
            return
        }
        isPaused = false
        heat = HeatGuard(marks: mac.heat)
        roundsWithoutProcessor = 0
        waitingSince = nil
        givingBackSince = nil
        roundsNotBack = 0
        isHandedOverTogether = isHandedOverTogether && isGivenBack
        lastRound = nil
        for index in fans.indices
        {
            fans[index].startAgain()
            fans[index].changedByOthers = []
            fans[index].isHandedOver = fans[index].isHandedOver && isGivenBack
        }
    }

    @discardableResult
    func stop() -> Bool
    {
        isStopped = true
        return giveBack()
    }

    @discardableResult
    func giveBack(mayHold: Bool = true, isLastTry: Bool = false) -> Bool
    {
        guard mayGiveBack else
        {
            isGivenBack = true
            return true
        }
        let outcome = returning.attempt(on: hardware, mayHold: mayHold, isLastTry: isLastTry)
        isGivenBack = outcome == .done
        isMacOSSlow = outcome == .waiting
        waitingSince = nil
        for index in fans.indices
        {
            fans[index].forgetWhatWasSent()
            fans[index].isWaiting = false
            fans[index].hasOurSpeed = false
            if isGivenBack
            {
                fans[index].note(.leaveToMacOS)
            }
        }
        return isGivenBack
    }

    private var hottestCore: Double?
    {
        temperatures[Sensor.hottestCore.id]
    }

    private var isProtecting: Bool
    {
        heat.isActive && settings.mode != .automatic && canWrite && !isPaused && fans.contains(where: isRunning)
    }

    private func isRunning(_ fan: Fan) -> Bool
    {
        fan.sent?.isRunning == true
    }

    private func hasLostItsFan(_ fan: Fan) -> Bool
    {
        fan.gaveUp == .writeFailed || fan.gaveUp == .neverLetGo
    }

    private func readFan(_ index: Int)
    {
        guard let reading = try? hardware.readFan(index), reading.speed.isFinite, reading.target.isFinite else
        {
            fans[index].reading = nil
            return
        }
        fans[index].reading = reading
        fans[index].noteLimits(reading.limits)
    }

    private func decideAll(seconds: Double) -> [Command]
    {
        let commands = fans.indices.map { decide($0, seconds: seconds) }
        if mac.movesTogether && commands.contains(.leaveToMacOS)
        {
            return commands.map { _ in .leaveToMacOS }
        }
        return commands
    }

    private func decide(_ index: Int, seconds: Double) -> Command
    {
        guard settings.mode != .automatic, !hasLostItsFan(fans[index]), let limits = fans[index].limits else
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
        return .run(min(max(speed, limits.minimum), mac.ceiling(for: limits)))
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

    private func checkWhatWasSent(_ index: Int, now: TimeInterval)
    {
        fans[index].changedByOthers.removeAll { now - $0 >= Self.meddlingWindow }
        guard let sent = fans[index].sent, let reading = fans[index].reading else
        {
            return
        }
        if matches(reading, sent)
        {
            fans[index].wasHeeded = true
            fans[index].unheededRounds = 0
        }
        else if let earlier = fans[index].sentEarlier, earlier != sent, matches(reading, earlier)
        {
            fans[index].unheededRounds = earlier.isRunning && sent.isRunning ? 0 : fans[index].unheededRounds + 1
        }
        else
        {
            fans[index].unheededRounds += 1
            if fans[index].wasHeeded
            {
                fans[index].changedByOthers.append(now)
            }
        }
    }

    private func isMeddledWith(_ fan: Fan) -> Bool
    {
        fan.changedByOthers.count >= Self.meddlingCount
    }

    private func send(_ command: Command, to index: Int)
    {
        let reading = fans[index].reading
        fans[index].isWaiting = false
        let isStillOurs = !command.isRunning && returning.taken.contains(index)
        if let reading, matches(reading, command), !isStillOurs
        {
            fans[index].note(command)
            fans[index].failedRounds = 0
            fans[index].isHandedOver = settings.mode == .automatic || fans[index].lostTo != nil
            if settings.mode == .automatic
            {
                fans[index].gaveUp = nil
                fans[index].lostTo = nil
            }
            return
        }

        do
        {
            switch command
            {
            case .leaveToMacOS:
                try release(index)
            case .run(let speed):
                guard try run(at: speed, fan: index) else
                {
                    fans[index].isWaiting = true
                    fans[index].forgetWhatWasSent()
                    return
                }
            }
            fans[index].note(command)
            fans[index].failedRounds = reading == nil ? fans[index].failedRounds + 1 : 0
        }
        catch
        {
            fans[index].forgetWhatWasSent()
            fans[index].failedRounds += 1
        }

        let isUseless = fans[index].failedRounds >= Self.roundsBeforeGivingUp || fans[index].unheededRounds >= Self.mostUnheededRounds
        if isUseless && !hasLostItsFan(fans[index])
        {
            fans[index].gaveUp = .writeFailed
            fans[index].lostTo = isMeddledWith(fans[index]) ? otherFanApp() : nil
            fans[index].curveSpeed = nil
            fans[index].forgetWhatWasSent()
            try? release(index)
        }
    }

    private func release(_ index: Int) throws
    {
        fans[index].hasOurSpeed = false
        try returning.release(index, on: hardware)
        if fans[index].lostTo != nil && (try? hardware.isManual(index)) == false
        {
            fans[index].isHandedOver = true
        }
    }

    private func run(at speed: Double, fan index: Int) throws -> Bool
    {
        if fans[index].reading?.isManual != true
        {
            fans[index].hasOurSpeed = false
            guard try take(index) else
            {
                return false
            }
        }
        do
        {
            returning.took(index)
            try hardware.setTarget(speed, fan: index)
            fans[index].hasOurSpeed = true
        }
        catch
        {
            if !fans[index].hasOurSpeed
            {
                try? release(index)
            }
            throw error
        }
        return true
    }

    private func take(_ index: Int) throws -> Bool
    {
        do
        {
            switch try hardware.take(index)
            {
            case .taken:
                return true
            case .waiting:
                return false
            case .unconfirmed:
                returning.took(index)
                return false
            }
        }
        catch
        {
            if (error as? HardwareError)?.kind != .refused
            {
                returning.took(index)
                try? release(index)
            }
            throw error
        }
    }

    private func checkWaiting(now: TimeInterval)
    {
        guard fans.contains(where: \.isWaiting) else
        {
            waitingSince = nil
            return
        }
        let since = waitingSince ?? now
        waitingSince = since
        if now - since >= Self.longestWait
        {
            for index in fans.indices where fans[index].isWaiting
            {
                fans[index].gaveUp = .neverLetGo
                fans[index].curveSpeed = nil
            }
        }
    }

    func status(secondsSinceRound: Double = 0) -> HelperStatus
    {
        HelperStatus(helperVersion: version,
                     isSimulated: hardware.isSimulated,
                     canWrite: canWrite,
                     isPaused: isPaused,
                     secondsSinceRound: secondsSinceRound,
                     offer: Offer(beyondCeiling: mac.beyondCeiling),
                     settings: settings,
                     fans: fans.map
                     { fan in
                         FanStatus(speed: fan.reading.map { $0.speed.rounded() }, target: fan.reading.map { $0.target.rounded() },
                                   isManual: fan.reading?.isManual, limits: fan.limits)
                     },
                     sensors: mac.sensors.filter { seenSensors.contains($0.id) }.map
                     { sensor in
                         SensorValue(id: sensor.id, name: sensor.name, group: sensor.group,
                                     celsius: temperatures[sensor.id].map { ($0 * 10).rounded() / 10 })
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
        if fans.contains(where: \.isWaiting)
        {
            list.append(Warning(kind: .waiting, text: "Waiting for macOS to let go of \(everyFan). This can take a few seconds."))
        }
        if isReturnSlow
        {
            list.append(Warning(kind: .waiting, text: "Giving \(everyFan) back to macOS. This can take a few seconds."))
        }
        if isProtecting
        {
            let verb = fans.count == 1 ? "is" : "are"
            let speed = mac.beyondCeiling == nil ? "Apple's limit" : "Apple's limit or faster"
            list.append(Warning(kind: .heatProtection, text: "The processor is very hot, so \(everyFan) \(verb) running at \(speed) until it cools."))
        }
        if roundsWithoutProcessor >= Self.roundsBeforeGivingUp && settings.mode != .automatic && canWrite
        {
            list.append(Warning(kind: .noProcessorReading, text: "The processor temperature cannot be read. A fan set below Apple's limit is with macOS until it can."))
        }
        for index in fans.indices
        {
            if let warning = warningForGivingUp(index)
            {
                list.append(warning)
            }
        }
        if roundsNotBack >= Self.roundsBeforeGivingUp && !isReturnSlow
        {
            list.append(Warning(kind: .writeFailed, text: "Tundra could not give \(everyFan) back to macOS yet. It keeps trying. If this stays here, restart the Mac."))
        }
        if fans.contains(where: isMeddledWith)
        {
            let text = otherAppName.map { "\($0) is also setting the fans and keeps changing them back. Quit it to let Tundra work." }
            list.append(Warning(kind: .otherProgram, text: text ?? "Another program may be setting the fans. They keep changing back after Tundra sets them."))
        }
        if let fileProblem
        {
            list.append(Warning(kind: .settingsFile, text: fileProblem))
        }
        return list
    }

    private var isReturnSlow: Bool
    {
        isMacOSSlow && !isGivenBack && !isPaused
    }

    private var everyFan: String
    {
        FanNames.all(fans.count)
    }

    private func warningForGivingUp(_ index: Int) -> Warning?
    {
        let name = FanNames.inSentence(index, of: fans.count)
        let returned = mac.movesTogether ? everyFan : name
        switch fans[index].gaveUp
        {
        case nil:
            return nil
        case .sensorLost:
            let sensor = mac.sensor(settings.fans[index].curve.sensor)?.name ?? "The sensor"
            return Warning(kind: .sensorLost, fan: index, text: "\(sensor) could not be read, so macOS is running \(returned).")
        case .writeFailed:
            if let rival = fans[index].lostTo
            {
                return Warning(kind: .otherProgram, fan: index, text: "\(rival) kept changing \(name) back, so Tundra stopped setting \(returned). Quit \(rival), then choose your mode again.")
            }
            if fans[index].reading?.isManual == true || (mac.movesTogether && !isGivenBack)
            {
                return Warning(kind: .writeFailed, fan: index, text: "\(name.startingSentence) stopped responding to Tundra and is not back with macOS yet. Tundra keeps trying. If this stays here, restart the Mac.")
            }
            return Warning(kind: .writeFailed, fan: index, text: "\(name.startingSentence) stopped responding to Tundra, so macOS is running \(returned).")
        case .neverLetGo:
            guard fans.firstIndex(where: { $0.gaveUp == .neverLetGo }) == index else
            {
                return nil
            }
            return Warning(kind: .writeFailed, fan: index, text: "macOS kept hold of the \(fans.count == 1 ? "fan" : "fans") for \(Int(Self.longestWait)) seconds, so Tundra stopped asking and macOS is running \(fans.count == 1 ? "it" : "them").")
        }
    }
}
