import Foundation

enum PretendMac: String, CaseIterable
{
    case oldIntel = "intel-2015"
    case intel = "intel-2019"
    case m1 = "m1"
    case oneFan = "m1-one-fan"
    case m4 = "m4"
    case stubbornM4 = "m4-stubborn"
    case m5 = "m5"
    case noFan = "no-fan"
    case desktop = "desktop"

    var model: String
    {
        switch self
        {
        case .oldIntel:
            return "MacBookPro11,4"
        case .intel:
            return "MacBookPro16,1"
        case .m1:
            return "MacBookPro18,1"
        case .oneFan:
            return "MacBookPro17,1"
        case .m4, .stubbornM4:
            return "Mac16,7"
        case .m5:
            return "Mac17,9"
        case .noFan:
            return "Mac16,12"
        case .desktop:
            return "Mac16,10"
        }
    }

    var hasBattery: Bool
    {
        self != .desktop
    }

    var isIntel: Bool
    {
        self == .oldIntel || self == .intel
    }

    fileprivate var limits: [FanLimits]
    {
        switch self
        {
        case .oldIntel:
            return [FanLimits(minimum: 2160, maximum: 6156), FanLimits(minimum: 2000, maximum: 5700)]
        case .intel:
            return [FanLimits(minimum: 1836, maximum: 5616), FanLimits(minimum: 1700, maximum: 5200)]
        case .m1:
            return [FanLimits(minimum: 1200, maximum: 5779), FanLimits(minimum: 1200, maximum: 5779)]
        case .oneFan:
            return [FanLimits(minimum: 1200, maximum: 7199)]
        case .m4, .stubbornM4, .m5:
            return [FanLimits(minimum: 2317, maximum: 7826), FanLimits(minimum: 2317, maximum: 7826)]
        case .noFan:
            return []
        case .desktop:
            return [FanLimits(minimum: 1000, maximum: 4900)]
        }
    }

    fileprivate var modeKey: String?
    {
        switch self
        {
        case .oldIntel, .noFan:
            return nil
        case .m5:
            return "md"
        default:
            return "Md"
        }
    }

    fileprivate var hasHold: Bool
    {
        self == .m4 || self == .stubbornM4 || self == .desktop
    }

    fileprivate var temperatureKeys: [String]
    {
        let palms = ["TB0T", "TB1T", "TB2T", "TW0P", "Ts0P", "Ts1P", "TH0a", "TH0b", "TaLP", "TaRF"]
        let unnamed = ["TCHP", "TPD0", "TVD0", "TTPD", "Tz11"]
        switch self
        {
        case .oldIntel:
            return ["TC0C", "TC1C", "TC2C", "TC3C", "TC4C", "TC0E", "TC0F", "TC0P", "TCGC", "TG0P", "TB0T", "TB1T", "TB2T",
                    "Th1H", "Th2H", "TM0P", "TW0P", "Ts0P"]
        case .intel:
            return Sensor.intel.compactMap(\.key).filter { $0 != "TC0C" }
        case .m1, .oneFan, .noFan:
            return Self.keys("Tp", 8) + Self.keys("Te", 2) + Self.keys("Tg", 4) + palms + unnamed
        case .m4, .stubbornM4, .desktop:
            return Self.keys("Tp", 12) + Self.keys("Te", 4) + Self.keys("Tg", 10) + palms + unnamed
        case .m5:
            return Self.keys("Tp", 23) + Self.keys("Tf", 8) + Self.keys("Tg", 42) + palms + unnamed
        }
    }

    fileprivate var hottestKey: String
    {
        switch self
        {
        case .oldIntel:
            return "TC1C"
        case .intel:
            return "TCMX"
        default:
            return "Tp00"
        }
    }

    private static func keys(_ letters: String, _ count: Int) -> [String]
    {
        (0..<count).map
        { number in
            let place = number * 4
            return letters + String(place / 36, radix: 36, uppercase: true) + String(place % 36, radix: 36, uppercase: true)
        }
    }
}

final class PretendSMC: SMCAccess
{
    struct Fan
    {
        var speed: Double
        var target: Double
        var mode: UInt8
        var limits: FanLimits

        var isManual: Bool
        {
            get { mode == 1 }
            set { mode = newValue ? 1 : 0 }
        }
    }

    enum Write: Equatable
    {
        case manual(Bool, fan: Int)
        case target(Double, fan: Int)
        case hold(Bool)
    }

    private struct Moment
    {
        var time: TimeInterval
        var fans: [Fan]
        var hold: UInt8
    }

    let mac: PretendMac
    let isSimulated = true

    var fans: [Fan]
    var fixedTemperatures: [String: Double] = [:]
    var brokenSensors: Set<String> = []
    var unreadableFans: Set<Int> = []
    var refusingFans: Set<Int> = []
    var refusingTargets: Set<Int> = []
    var ignoringFans: Set<Int> = []
    var isRefusingHold = false
    var isHoldUnreadable = false
    var isLettingGo = true
    var secondsToLetGo: [TimeInterval]
    var isTakingBack = false
    var isReadingLate = false
    var failingWrites: [String: Int] = [:]
    var deafKeys: Set<String> = []
    var misreadings: [String: [Double]] = [:]
    var missingListPlaces: Set<Int> = []
    var isGuarded: Bool
    var otherBits: UInt16 = 0
    var passingErrors: [String: Int] = [:]
    var types: [String: SMCInfo]
    private(set) var hold: UInt8 = 0
    private(set) var writes: [Write] = []
    private(set) var readCount = 0

    private var time: TimeInterval?
    private var heldSince: TimeInterval?
    private var past: [Moment] = []
    private static let slowness: Double = 2.5
    private static let idsByKey = Dictionary((Sensor.intel + Sensor.appleSilicon).map { ($0.key ?? "", $0.id) }, uniquingKeysWith: { first, _ in first })

    private static let shares: [String: Double] = [
        "processor-nearby": 0.75, "processor-tcsa": 0.8, "graphics-card": 0.7, "graphics-nearby": 0.62,
        "graphics-intel": 0.74, "battery-hottest": 0.12, "battery-1": 0.1, "battery-2": 0.12,
        "airflow-left": 0.22, "airflow-right": 0.18, "airflow-pipe-1": 0.6, "airflow-pipe-2": 0.63,
        "airflow-ta0v": 0.01, "other-palm-1": 0.08, "other-palm-2": 0.06, "other-memory": 0.55,
        "other-board": 0.68, "other-chipset": 0.58, "other-wifi": 0.55
    ]

    init(_ mac: PretendMac = .intel)
    {
        self.mac = mac
        isLettingGo = mac != .stubbornM4
        isGuarded = mac.hasHold
        let resting: UInt8 = isGuarded ? 3 : 0
        fans = mac.limits.map { Fan(speed: $0.minimum * 1.2, target: $0.minimum * 1.2, mode: resting, limits: $0) }

        secondsToLetGo = fans.map { _ in 4 }
        types = [:]
        for index in fans.indices
        {
            for ending in ["Ac", "Tg", "Mn", "Mx"]
            {
                types["F\(index)\(ending)"] = mac == .oldIntel ? SMCNumber.fixedPoint : SMCNumber.float
            }
            if let ending = mac.modeKey
            {
                types["F\(index)\(ending)"] = SMCNumber.byte
            }
        }
        if mac != .noFan
        {
            types["FNum"] = SMCNumber.byte
        }
        if mac == .oldIntel
        {
            types["FS! "] = SMCNumber.word
        }
        if mac.hasHold
        {
            types["Ftst"] = SMCNumber.byte
        }
        for key in mac.temperatureKeys
        {
            types[key] = mac.isIntel ? SMCNumber.temperature : SMCNumber.float
        }
    }

    func asMac(isRoot: Bool = true, givesBackFirst: Bool = false) throws -> MacFans
    {
        try MacFans(smc: self, model: mac.model, isRoot: isRoot, hasBattery: mac.hasBattery, givesBackFirst: givesBackFirst)
    }

    func advance(to now: TimeInterval)
    {
        let seconds = min(max(now - (time ?? now), 0), 5)
        past.append(Moment(time: time ?? now, fans: fans, hold: hold))
        while past.count > 1 && past[1].time <= now - 1
        {
            past.removeFirst()
        }
        time = now
        let share = 1 - exp(-seconds / Self.slowness)
        for index in fans.indices
        {
            if isGuarded && hold == 0 && (isTakingBack || !fans[index].isManual)
            {
                fans[index].mode = 3
            }
            if !fans[index].isManual && hold == 0 && fans[index].limits.isSensible
            {
                fans[index].target = macOSTarget(for: fans[index].limits)
            }
            fans[index].speed += (fans[index].target - fans[index].speed) * share
        }
    }

    func sleep()
    {
        hold = 0
        heldSince = nil
        for index in fans.indices
        {
            fans[index].mode = isGuarded ? 3 : 0
        }
    }

    func forgetWrites()
    {
        writes = []
    }

    func info(_ key: String) throws -> SMCInfo
    {
        try failInPassing(key)
        guard let info = types[key] else
        {
            throw HardwareError(text: "The pretend Mac has no \(key).", kind: .noSuchKey)
        }
        return info
    }

    func keys() throws -> [String]
    {
        try failInPassing("#KEY")
        let all = types.keys.sorted()
        return try wholeList(all.count)
        { place in
            guard !missingListPlaces.contains(place) else
            {
                throw HardwareError(text: "The pretend Mac cannot say what key number \(place) is.")
            }
            return all[place]
        }
    }

    func read(_ key: String) throws -> SMCValue
    {
        readCount += 1
        let info = try info(key)
        var value = try value(of: key)
        if let wrong = misreadings[key]?.first
        {
            misreadings[key]?.removeFirst()
            value = wrong
        }
        return SMCValue(type: info.type, bytes: try Self.bytes(value, as: info))
    }

    func write(_ key: String, type: String, bytes: [UInt8]) throws
    {
        let info = try info(key)
        guard info == SMCInfo(type: type, size: bytes.count), let value = SMCNumber.decode(type: type, bytes: bytes) else
        {
            throw HardwareError(text: "\(key) is not the kind of value expected.")
        }
        if let left = failingWrites[key], left > 0
        {
            failingWrites[key] = left - 1
            throw HardwareError(text: "The pretend Mac was too busy to write \(key).")
        }
        guard !deafKeys.contains(key) else
        {
            return
        }
        if key == "Ftst"
        {
            try writeHold(UInt8(value))
        }
        else if key == "FS! "
        {
            try writeBits(UInt16(value))
        }
        else if let (fan, ending) = Self.fan(in: key), fans.indices.contains(fan)
        {
            switch ending
            {
            case "Tg":
                try writeTarget(value, fan: fan)
            case "Md", "md":
                try writeMode(UInt8(value), fan: fan)
            default:
                throw Self.refusal(key)
            }
        }
        else
        {
            throw Self.refusal(key)
        }
    }

    private func writeHold(_ value: UInt8) throws
    {
        guard !isRefusingHold else
        {
            throw HardwareError(text: "The pretend Ftst cannot be written.")
        }
        writes.append(.hold(value != 0))
        if value != hold
        {
            heldSince = value == 0 ? nil : time
        }
        hold = value
    }

    private func writeBits(_ bits: UInt16) throws
    {
        for fan in fans.indices
        {
            let isOn = bits & (1 << UInt16(fan)) != 0
            if isOn != fans[fan].isManual
            {
                try writeMode(isOn ? 1 : 0, fan: fan)
            }
        }
        otherBits = bits & ~(UInt16(1 << fans.count) - 1)
    }

    private func writeMode(_ mode: UInt8, fan: Int) throws
    {
        guard !refusingFans.contains(fan) else
        {
            throw Self.refusal("the mode of fan \(fan)")
        }
        if isGuarded
        {
            let held = heldSince.map { (time ?? $0) - $0 } ?? .infinity
            let wait = secondsToLetGo.indices.contains(fan) ? secondsToLetGo[fan] : 4
            guard hold == 1, isLettingGo, held >= wait else
            {
                throw Self.refusal("the mode of fan \(fan)")
            }
        }
        writes.append(.manual(mode == 1, fan: fan))
        if !ignoringFans.contains(fan)
        {
            fans[fan].mode = mode
        }
    }

    private func writeTarget(_ speed: Double, fan: Int) throws
    {
        guard !refusingFans.contains(fan), !refusingTargets.contains(fan) else
        {
            throw Self.refusal("the target of fan \(fan)")
        }
        writes.append(.target(speed, fan: fan))
        if !ignoringFans.contains(fan)
        {
            fans[fan].target = speed
        }
    }

    private static func refusal(_ what: String) -> HardwareError
    {
        HardwareError(text: "The pretend Mac refused \(what).", kind: .refused)
    }

    private func failInPassing(_ key: String) throws
    {
        if let left = passingErrors[key], left > 0
        {
            passingErrors[key] = left - 1
            throw HardwareError(text: "The pretend Mac was too busy for \(key).")
        }
    }

    private static func fan(in key: String) -> (Int, String)?
    {
        guard key.first == "F", key.count == 4, let index = Int(key.dropFirst().prefix(1)) else
        {
            return nil
        }
        return (index, String(key.suffix(2)))
    }

    private func value(of key: String) throws -> Double
    {
        if key == "FNum"
        {
            return Double(fans.count)
        }
        if key == "Ftst"
        {
            guard !isHoldUnreadable else
            {
                throw HardwareError(text: "The pretend Ftst cannot be read.")
            }
            return Double(shown.hold)
        }
        if key == "FS! "
        {
            return Double(fans.indices.reduce(otherBits) { $0 | (shown.fans[$1].isManual ? 1 << UInt16($1) : 0) })
        }
        if let (fan, ending) = Self.fan(in: key), fans.indices.contains(fan)
        {
            guard !unreadableFans.contains(fan) else
            {
                throw HardwareError(text: "The pretend fan \(fan) cannot be read.")
            }
            let shown = shown.fans[fan]
            switch ending
            {
            case "Ac":
                return shown.speed
            case "Tg":
                return shown.target
            case "Mn":
                return fans[fan].limits.minimum
            case "Mx":
                return fans[fan].limits.maximum
            default:
                return Double(shown.mode)
            }
        }
        return try temperature(key)
    }

    private var shown: Moment
    {
        let present = Moment(time: time ?? 0, fans: fans, hold: hold)
        return isReadingLate ? past.first ?? present : present
    }

    private func temperature(_ key: String) throws -> Double
    {
        let id = Self.idsByKey[key] ?? key
        guard !brokenSensors.contains(id), !brokenSensors.contains(key) else
        {
            throw HardwareError(text: "The pretend \(key) cannot be read.")
        }
        if let fixed = fixedTemperatures[id] ?? fixedTemperatures[key]
        {
            return fixed
        }
        let core = fixedTemperatures[Sensor.hottestCore.id] ?? coreTemperature
        let spread = Double(key.utf8.reduce(0) { $0 * 3 + Int($1) } % 7) * 1.2
        if key == "Tz11"
        {
            return 0
        }
        if key == "TTPD"
        {
            return -306_783_232
        }
        if key == mac.hottestKey
        {
            return core
        }
        if key.hasPrefix("Tg")
        {
            return 21 + (core - 21) * 0.8 - spread / 3
        }
        guard let share = Self.shares[id] else
        {
            return id.hasPrefix("other") ? 21 + (core - 21) * 0.3 : core - 1 - spread
        }
        return 21 + (core - 21) * share
    }

    private var coreTemperature: Double
    {
        let now = time ?? 0
        let wave = 68 + 12 * sin(now / 35) + 2 * sin(now / 3)
        let average = fans.isEmpty ? 0 : fans.map(\.speed).reduce(0, +) / Double(fans.count)
        return wave - average / 7500 * 10
    }

    private func macOSTarget(for limits: FanLimits) -> Double
    {
        let part = min(max((coreTemperature - 60) / 40, 0), 1)
        return limits.minimum + part * (limits.maximum - limits.minimum)
    }

    private static func bytes(_ value: Double, as info: SMCInfo) throws -> [UInt8]
    {
        switch info
        {
        case SMCNumber.float:
            return SMCNumber.floatBytes(value)
        case SMCNumber.byte:
            return [UInt8(value)]
        case SMCNumber.word:
            return SMCNumber.wordBytes(UInt16(value))
        case SMCNumber.fixedPoint:
            if let bytes = SMCNumber.fixedPointBytes(value)
            {
                return bytes
            }
        case SMCNumber.temperature:
            if value.isFinite, abs(value) < 128
            {
                return SMCNumber.wordBytes(UInt16(bitPattern: Int16((value * 256).rounded())))
            }
        default:
            break
        }
        throw HardwareError(text: "The pretend Mac cannot store \(value) as \(info.type).")
    }
}
