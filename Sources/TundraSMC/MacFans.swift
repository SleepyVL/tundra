import Foundation

final class MacFans: FanHardware
{
    private struct Fan
    {
        var isSwitchKnown: Bool
        var target: SMCInfo?
        var limits: FanLimits
    }

    static let notRoot = "The helper is not running as root, so it can look but not touch."
    private static let triesForLimits = 5

    let abilities: MacAbilities
    let readOnlyReason: String?
    let lookingOnlyReason: String?
    let sensorProblem: String?

    private let smc: SMCAccess
    private let switches: FanSwitches
    private let fans: [Fan]
    private let found: FoundSensors
    private var workingCores: Set<String> = []

    var isSimulated: Bool
    {
        smc.isSimulated
    }

    init(switches: FanSwitches, model: String, hasBattery: () -> Bool, givesBackFirst: Bool) throws
    {
        self.switches = switches
        smc = switches.smc
        if givesBackFirst && switches.mayGiveBack
        {
            var first = GiveBack()
            _ = first.attempt(on: switches)
        }
        if let problem = switches.problem
        {
            throw problem
        }

        let smc = switches.smc
        fans = try (0..<switches.fanCount).map
        { fan in
            Fan(isSwitchKnown: switches.isKnown(fan),
                target: try smc.infoIfPresent("F\(fan)Tg"),
                limits: try Self.limits(of: fan, in: smc))
        }
        lookingOnlyReason = Self.reasonToOnlyLook(fans: fans, count: switches.countSaid, model: model, hasBattery: hasBattery)
        readOnlyReason = lookingOnlyReason ?? (switches.isRoot ? nil : Self.notRoot)

        do
        {
            found = try FoundSensors.look(in: smc)
            sensorProblem = nil
        }
        catch
        {
            found = FoundSensors(isAppleSilicon: false, list: [.hottestCore], cores: [], graphics: [])
            sensorProblem = (error as? HardwareError)?.text ?? "The sensors could not be listed."
        }

        abilities = MacAbilities(fanCount: fans.count,
                                 beyondCeiling: fans.isEmpty ? nil : Limits.measuredCeilings[model],
                                 heat: found.isAppleSilicon ? .appleSilicon : .intel,
                                 movesTogether: switches.movesTogether,
                                 sensors: found.list)
    }

    convenience init(smc: SMCAccess, model: String, isRoot: Bool, hasBattery: Bool, givesBackFirst: Bool = true) throws
    {
        try self.init(switches: FanSwitches(smc: smc, isRoot: isRoot), model: model, hasBattery: { hasBattery },
                      givesBackFirst: givesBackFirst)
    }

    static func thisMac(isRoot: Bool = geteuid() == 0) throws -> MacFans
    {
        try MacFans(switches: FanSwitches(smc: SMCConnection(), isRoot: isRoot), model: model,
                    hasBattery: { Battery.isPresent(waitingUpTo: 0) }, givesBackFirst: false)
    }

    static var model: String
    {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var name = [UInt8](repeating: 0, count: max(size, 1))
        guard sysctlbyname("hw.model", &name, &size, nil, 0) == 0 else
        {
            return "unknown Mac"
        }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func limits(of fan: Int, in smc: SMCAccess) throws -> FanLimits
    {
        var limits = FanLimits(minimum: .nan, maximum: .nan)
        for _ in 0..<triesForLimits where !limits.isSensible
        {
            limits = FanLimits(minimum: try limit("F\(fan)Mn", in: smc), maximum: try limit("F\(fan)Mx", in: smc))
        }
        return limits
    }

    private static func limit(_ key: String, in smc: SMCAccess) throws -> Double
    {
        guard try smc.infoIfPresent(key) != nil else
        {
            return .nan
        }
        return SMCNumber.decode(try smc.patiently { try smc.read(key) }) ?? .nan
    }

    private static func reasonToOnlyLook(fans: [Fan], count: Int, model: String, hasBattery: () -> Bool) -> String?
    {
        if count == 0
        {
            return "This Mac has no fan, so there is nothing to control."
        }
        if !hasBattery()
        {
            return "Tundra only controls the fans of a MacBook. This \(model) has no battery, so it can look but not touch."
        }
        if count > FanSwitches.mostFans
        {
            return "This \(model) says it has \(count) fans, which makes no sense, so Tundra can look but not touch."
        }
        if fans.contains(where: { !$0.isSwitchKnown || ($0.target != SMCNumber.float && $0.target != SMCNumber.fixedPoint) })
        {
            return "Tundra does not know how the fans of this \(model) are switched, so it can look but not touch."
        }
        if fans.contains(where: { !$0.limits.isSensible })
        {
            return "The fan limits of this \(model) make no sense, so Tundra can look but not touch."
        }
        return nil
    }

    var fanCount: Int
    {
        switches.fanCount
    }

    var movesTogether: Bool
    {
        switches.movesTogether
    }

    var mayGiveBack: Bool
    {
        switches.mayGiveBack
    }

    var mustStopHolding: Bool
    {
        switches.mustStopHolding
    }

    func advance(to time: TimeInterval)
    {
        smc.advance(to: time)
    }

    func readFan(_ index: Int) throws -> FanReading
    {
        guard fans.indices.contains(index) else
        {
            throw HardwareError(text: "There is no fan \(index).")
        }
        return FanReading(speed: try smc.number("F\(index)Ac"),
                          target: try smc.number("F\(index)Tg"),
                          isManual: try isManual(index),
                          limits: FanLimits(minimum: (try? smc.number("F\(index)Mn")) ?? .nan,
                                            maximum: (try? smc.number("F\(index)Mx")) ?? .nan))
    }

    func isManual(_ fan: Int) throws -> Bool
    {
        try switches.isManual(fan)
    }

    func readTemperatures() -> [String: Double]
    {
        var temperatures: [String: Double] = [:]
        var failed: Set<String> = []
        for sensor in found.list
        {
            guard let key = sensor.key else
            {
                continue
            }
            guard let celsius = try? smc.number(key) else
            {
                failed.insert(sensor.id)
                continue
            }
            if Sensor.isReal(celsius)
            {
                temperatures[sensor.id] = celsius
            }
        }

        let cores = found.cores.filter { temperatures[$0] != nil }
        workingCores.formUnion(cores)
        let isBlind = [Set(found.cores), workingCores].contains { $0.intersection(failed).count * 2 > $0.count }
        let hottest = ([Sensor.hottestCore.id] + cores).compactMap { temperatures[$0] }.max()
        temperatures[Sensor.hottestCore.id] = isBlind ? nil : hottest
        if !found.graphics.isEmpty
        {
            temperatures[Sensor.graphicsHottest.id] = found.graphics.compactMap { temperatures[$0] }.max()
        }
        return temperatures
    }

    func take(_ fan: Int) throws -> Takeover
    {
        try checkSetting(fan)
        do
        {
            try switches.setManual(true, fan: fan)
        }
        catch let error as HardwareError where error.kind == .refused && movesTogether
        {
            try askMacOSToLetGo()
            return .waiting
        }
        guard movesTogether, (try? isManual(fan)) != true else
        {
            return .taken
        }
        try? askMacOSToLetGo()
        return .unconfirmed
    }

    private func askMacOSToLetGo() throws
    {
        if !isHoldingOffMacOS()
        {
            try holdOffMacOS()
        }
    }

    func letGo(_ fan: Int) throws
    {
        try switches.letGo(fan)
    }

    func isHoldingOffMacOS() -> Bool
    {
        switches.isHoldingOffMacOS()
    }

    func holdOffMacOS() throws
    {
        try switches.holdOffMacOS()
    }

    func stopHoldingOffMacOS() throws
    {
        try switches.stopHoldingOffMacOS()
    }

    func setTarget(_ speed: Double, fan: Int) throws
    {
        try checkSetting(fan)
        let limits = FanLimits(minimum: try smc.number("F\(fan)Mn"), maximum: try smc.number("F\(fan)Mx"))
        guard limits.isSensible, speed.isFinite, speed >= limits.minimum, speed <= abilities.ceiling(for: limits) else
        {
            throw HardwareError(text: "\(speed) rpm is not a speed this fan may be given.")
        }
        let bytes = fans[fan].target == SMCNumber.fixedPoint ? SMCNumber.fixedPointBytes(speed) : SMCNumber.floatBytes(speed)
        guard let bytes, let type = fans[fan].target?.type else
        {
            throw HardwareError(text: "\(speed) rpm cannot be written down for this fan.")
        }
        try smc.write("F\(fan)Tg", type: type, bytes: bytes)
    }

    private func checkSetting(_ fan: Int) throws
    {
        if let readOnlyReason
        {
            throw HardwareError(text: readOnlyReason)
        }
        guard fans.indices.contains(fan) else
        {
            throw HardwareError(text: "There is no such fan.")
        }
    }
}
