import Foundation

struct FanCurve: Codable, Equatable, Sendable
{
    static let hysteresis: Double = 3
    static let easeDown: Double = 50
    static let step: Double = 10

    var sensor = Sensor.hottestCore.id
    var startTemperature: Double = 55
    var fullTemperature: Double = 90

    func checked(for mac: MacAbilities) throws -> FanCurve
    {
        guard mac.sensor(sensor) != nil else
        {
            throw SettingsProblem.unknownSensor(sensor)
        }
        let range = Limits.curveTemperatures
        var safe = self
        let lastStart = range.upperBound - Limits.smallestCurveSpan
        safe.startTemperature = try TundraSettings.limited(startTemperature, to: range.lowerBound...lastStart, name: "start temperature")
        safe.fullTemperature = try TundraSettings.limited(fullTemperature, to: range, name: "full temperature")
        safe.fullTemperature = max(safe.fullTemperature, safe.startTemperature + Limits.smallestCurveSpan)
        return safe
    }

    func speed(at temperature: Double, limits: FanLimits) -> Double
    {
        if temperature <= startTemperature
        {
            return limits.minimum
        }
        if temperature >= fullTemperature
        {
            return limits.maximum
        }
        let part = (temperature - startTemperature) / (fullTemperature - startTemperature)
        let exact = limits.minimum + part * (limits.maximum - limits.minimum)
        let rounded = (exact / Self.step).rounded() * Self.step
        return min(max(rounded, limits.minimum), limits.maximum)
    }

    func next(after current: Double?, temperature: Double, seconds: Double, limits: FanLimits) -> Double
    {
        let wanted = speed(at: temperature, limits: limits)
        guard let current, wanted < current else
        {
            return wanted
        }
        let settled = speed(at: temperature + Self.hysteresis, limits: limits)
        if settled >= current
        {
            return current
        }
        let elapsed = min(max(seconds, 0), 5)
        return max(settled, current - Self.easeDown * elapsed)
    }
}
