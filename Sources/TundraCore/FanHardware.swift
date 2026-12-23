import Foundation

struct FanLimits: Codable, Equatable, Sendable
{
    var minimum: Double
    var maximum: Double

    var isSensible: Bool
    {
        minimum.isFinite && maximum.isFinite && minimum > 0 && maximum > minimum
            && maximum >= Limits.slowestMaximum && maximum <= Limits.fastestSensible
    }
}

struct FanReading: Equatable, Sendable
{
    var speed: Double
    var target: Double
    var isManual: Bool
    var limits: FanLimits
}

struct HardwareError: Error, Equatable
{
    enum Kind: Equatable, Sendable
    {
        case refused
        case noSuchKey
        case other
    }

    var text: String
    var kind: Kind = .other
}

struct HeatMarks: Equatable, Sendable
{
    var hot: Double
    var cool: Double

    static let intel = HeatMarks(hot: 95, cool: 85)
    static let appleSilicon = HeatMarks(hot: 100, cool: 90)
}

struct MacAbilities: Equatable, Sendable
{
    var fanCount: Int
    var beyondCeiling: Double?
    var heat: HeatMarks
    var movesTogether: Bool
    var sensors: [Sensor]

    func ceiling(for limits: FanLimits) -> Double
    {
        max(beyondCeiling ?? 0, limits.maximum)
    }

    func sensor(_ id: String) -> Sensor?
    {
        sensors.first { $0.id == id }
    }
}

enum Takeover: Equatable, Sendable
{
    case taken
    case waiting
    case unconfirmed
}

protocol FanHardware: FanReturning
{
    var isSimulated: Bool { get }
    var readOnlyReason: String? { get }
    var abilities: MacAbilities { get }

    func advance(to time: TimeInterval)
    func readFan(_ index: Int) throws -> FanReading
    func readTemperatures() -> [String: Double]
    func take(_ fan: Int) throws -> Takeover
    func setTarget(_ speed: Double, fan: Int) throws
}
