import Foundation

final class SimulatedFans: FanHardware
{
    struct Fan
    {
        var speed: Double
        var target: Double
        var isManual: Bool
        var limits: FanLimits
    }

    enum Write: Equatable
    {
        case manual(Bool, fan: Int)
        case target(Double, fan: Int)
    }

    let isSimulated = true
    var readOnlyReason: String?

    var fans = [Fan(speed: 2200, target: 2200, isManual: false, limits: FanLimits(minimum: 1836, maximum: 5616)),
                Fan(speed: 2040, target: 2040, isManual: false, limits: FanLimits(minimum: 1700, maximum: 5200))]
    var fixedTemperatures: [String: Double] = [:]
    var brokenSensors: Set<String> = []
    var unreadableFans: Set<Int> = []
    var refusingFans: Set<Int> = []
    var ignoringFans: Set<Int> = []
    private(set) var writes: [Write] = []

    private var time: TimeInterval?
    private static let slowness: Double = 2.5

    private static let shares: [String: Double] = [
        "processor-nearby": 0.75, "processor-tcsa": 0.8, "graphics-card": 0.7, "graphics-nearby": 0.62,
        "graphics-intel": 0.74, "battery-hottest": 0.12, "battery-1": 0.1, "battery-2": 0.12,
        "airflow-left": 0.22, "airflow-right": 0.18, "airflow-pipe-1": 0.6, "airflow-pipe-2": 0.63,
        "airflow-ta0v": 0.01, "other-palm-1": 0.08, "other-palm-2": 0.06, "other-memory": 0.55,
        "other-board": 0.68, "other-chipset": 0.58, "other-wifi": 0.55
    ]

    func advance(to now: TimeInterval)
    {
        let seconds = min(max(now - (time ?? now), 0), 5)
        time = now
        for index in fans.indices
        {
            if !fans[index].isManual
            {
                fans[index].target = macOSTarget(for: fans[index].limits)
            }
            let share = 1 - exp(-seconds / Self.slowness)
            fans[index].speed += (fans[index].target - fans[index].speed) * share
        }
    }

    private var coreTemperature: Double
    {
        let now = time ?? 0
        let wave = 68 + 12 * sin(now / 35) + 2 * sin(now / 3)
        let cooling = (fans[0].speed + fans[1].speed) / 2 / Limits.ceiling * 10
        return wave - cooling
    }

    private func macOSTarget(for limits: FanLimits) -> Double
    {
        let part = min(max((coreTemperature - 60) / 40, 0), 1)
        return limits.minimum + part * (limits.maximum - limits.minimum)
    }

    func readFan(_ index: Int) throws -> FanReading
    {
        guard fans.indices.contains(index), !unreadableFans.contains(index) else
        {
            throw HardwareError(text: "The simulated fan \(index) cannot be read.")
        }
        let fan = fans[index]
        return FanReading(speed: fan.speed, target: fan.target, isManual: fan.isManual, limits: fan.limits)
    }

    func readTemperatures() -> [String: Double]
    {
        var found: [String: Double] = [:]
        let core = fixedTemperatures[Sensor.hottestCore.id] ?? coreTemperature
        found[Sensor.hottestCore.id] = core
        for (index, sensor) in Sensor.all.dropFirst().enumerated()
        {
            let spread = Double(index % 5) * 1.5
            let share = Self.shares[sensor.id] ?? (sensor.group == .other ? 0.3 : 0.9)
            found[sensor.id] = sensor.group == .processor && Self.shares[sensor.id] == nil ? core - spread : 21 + (core - 21) * share
        }
        found.merge(fixedTemperatures) { _, fixed in fixed }
        return found.filter { !brokenSensors.contains($0.key) }
    }

    func setManual(_ manual: Bool, fan: Int) throws
    {
        try checkWriting(fan)
        writes.append(.manual(manual, fan: fan))
        if !ignoringFans.contains(fan)
        {
            fans[fan].isManual = manual
        }
    }

    func setTarget(_ speed: Double, fan: Int) throws
    {
        try checkWriting(fan)
        writes.append(.target(speed, fan: fan))
        if !ignoringFans.contains(fan)
        {
            fans[fan].target = speed
        }
    }

    private func checkWriting(_ fan: Int) throws
    {
        if let readOnlyReason
        {
            throw HardwareError(text: readOnlyReason)
        }
        guard fans.indices.contains(fan), !refusingFans.contains(fan) else
        {
            throw HardwareError(text: "The simulated fan \(fan) refused.")
        }
    }

    func forgetWrites()
    {
        writes = []
    }
}
