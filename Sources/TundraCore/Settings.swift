import Foundation

enum Limits
{
    static let supportedModel = "MacBookPro16,1"
    static let ceiling: Double = 7500
    static let curveTemperatures: ClosedRange<Double> = 20...105
    static let smallestCurveSpan: Double = 5
}

enum FanMode: String, Codable, CaseIterable, Sendable
{
    case automatic
    case fullBlast
    case beyondLimit
    case custom
}

enum SettingsProblem: Error, Equatable
{
    case notANumber(String)
    case wrongFanCount(Int)
    case unknownSensor(String)

    var text: String
    {
        switch self
        {
        case .notANumber(let name):
            return "The \(name) is not a usable number."
        case .wrongFanCount(let count):
            return "Settings need exactly two fans, not \(count)."
        case .unknownSensor(let name):
            return "There is no sensor called \(name.prefix(40))."
        }
    }
}

struct FanPlan: Codable, Equatable, Sendable
{
    enum Kind: String, Codable, Sendable
    {
        case fixed
        case curve
    }

    var kind: Kind = .curve
    var fixedSpeed: Double = 3500
    var curve = FanCurve()
}

struct TundraSettings: Codable, Equatable, Sendable
{
    var mode: FanMode = .automatic
    var beyondSpeed: Double = Limits.ceiling
    var fans = [FanPlan(), FanPlan()]

    func checked() throws -> TundraSettings
    {
        guard fans.count == 2 else
        {
            throw SettingsProblem.wrongFanCount(fans.count)
        }
        var safe = self
        safe.beyondSpeed = try Self.limited(beyondSpeed, to: 0...Limits.ceiling, name: "speed past Apple's limit")
        for index in fans.indices
        {
            safe.fans[index].fixedSpeed = try Self.limited(fans[index].fixedSpeed, to: 0...Limits.ceiling, name: "fixed speed")
            safe.fans[index].curve = try fans[index].curve.checked()
        }
        return safe
    }

    static func limited(_ value: Double, to range: ClosedRange<Double>, name: String) throws -> Double
    {
        guard value.isFinite else
        {
            throw SettingsProblem.notANumber(name)
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
