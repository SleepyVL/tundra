import Foundation

final class MacFans: FanHardware
{
    let isSimulated = false
    let readOnlyReason: String?

    private let smc: SMCConnection

    init(model: String = MacFans.model, isRoot: Bool = geteuid() == 0) throws
    {
        smc = try SMCConnection()
        readOnlyReason = Self.reasonNotToWrite(model: model, isRoot: isRoot)
    }

    static func reasonNotToWrite(model: String, isRoot: Bool) -> String?
    {
        if model != Limits.supportedModel
        {
            return "Tundra only controls the fans of a \(Limits.supportedModel). This Mac is a \(model), so it can look but not touch."
        }
        return isRoot ? nil : "The helper is not running as root, so it can look but not touch."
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

    func readFan(_ index: Int) throws -> FanReading
    {
        FanReading(speed: try number("F\(index)Ac"),
                   target: try number("F\(index)Tg"),
                   isManual: try number("F\(index)Md") != 0,
                   limits: FanLimits(minimum: try number("F\(index)Mn"), maximum: try number("F\(index)Mx")))
    }

    func readTemperatures() -> [String: Double]
    {
        var found: [String: Double] = [:]
        for sensor in Sensor.all
        {
            if let celsius = try? number(sensor.key), Sensor.isReal(celsius)
            {
                found[sensor.id] = celsius
            }
        }
        return found
    }

    func setManual(_ manual: Bool, fan: Int) throws
    {
        try checkWriting(fan)
        try smc.write("F\(fan)Md", type: "ui8 ", bytes: [manual ? 1 : 0])
    }

    func setTarget(_ speed: Double, fan: Int) throws
    {
        try checkWriting(fan)
        let minimum = try number("F\(fan)Mn")
        guard speed.isFinite, speed >= minimum, speed <= Limits.ceiling else
        {
            throw HardwareError(text: "\(speed) rpm is not a speed the fans may be given.")
        }
        try smc.write("F\(fan)Tg", type: "flt ", bytes: SMCNumber.floatBytes(speed))
    }

    private func checkWriting(_ fan: Int) throws
    {
        if let readOnlyReason
        {
            throw HardwareError(text: readOnlyReason)
        }
        guard fan == 0 || fan == 1 else
        {
            throw HardwareError(text: "There is no fan \(fan).")
        }
    }

    private func number(_ key: String) throws -> Double
    {
        let value = try smc.read(key)
        guard let number = SMCNumber.decode(type: value.type, bytes: value.bytes) else
        {
            throw HardwareError(text: "\(key) did not hold a number.")
        }
        return number
    }
}
