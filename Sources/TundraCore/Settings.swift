import Foundation

enum Limits
{
    static let measuredCeilings: [String: Double] = ["MacBookPro16,1": 7500]
    static let fastestSensible: Double = 12000
    static let slowestMaximum: Double = 2000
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
    case beyondNotOffered

    var text: String
    {
        switch self
        {
        case .notANumber(let name):
            return "The \(name) is not a usable number."
        case .wrongFanCount(let count):
            return "Those settings are for \(count) fans, and this Mac has a different number."
        case .unknownSensor(let name):
            return "There is no sensor called \(name.prefix(40))."
        case .beyondNotOffered:
            return "Nobody has measured how far past Apple's limit the fans of this MacBook can go, so Tundra stops at the limit."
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
    var beyondSpeed: Double = 7500
    var fans = [FanPlan(), FanPlan()]

    static func standard(for mac: MacAbilities) -> TundraSettings
    {
        TundraSettings(fans: Array(repeating: FanPlan(), count: mac.fanCount))
    }

    func checked(for mac: MacAbilities) throws -> TundraSettings
    {
        guard fans.count == mac.fanCount else
        {
            throw SettingsProblem.wrongFanCount(fans.count)
        }
        guard mode != .beyondLimit || mac.beyondCeiling != nil else
        {
            throw SettingsProblem.beyondNotOffered
        }
        let speeds = 0...(mac.beyondCeiling ?? Limits.fastestSensible)
        var safe = self
        safe.beyondSpeed = try Self.limited(beyondSpeed, to: speeds, name: "speed past Apple's limit")
        for index in fans.indices
        {
            safe.fans[index].fixedSpeed = try Self.limited(fans[index].fixedSpeed, to: speeds, name: "fixed speed")
            safe.fans[index].curve = try fans[index].curve.checked(for: mac)
        }
        return safe
    }

    func fitted(to mac: MacAbilities) throws -> TundraSettings
    {
        var fitting = self
        fitting.fans = (0..<mac.fanCount).map { fans.indices.contains($0) ? fans[$0] : FanPlan() }
        if mode == .beyondLimit && mac.beyondCeiling == nil
        {
            fitting.mode = .automatic
        }
        return try fitting.checked(for: mac)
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
