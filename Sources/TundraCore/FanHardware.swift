import Foundation

struct FanLimits: Codable, Equatable, Sendable
{
    var minimum: Double
    var maximum: Double

    var isSensible: Bool
    {
        minimum.isFinite && maximum.isFinite && minimum > 0 && maximum > minimum && maximum <= Limits.ceiling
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
    var text: String
}

protocol FanHardware: AnyObject
{
    var isSimulated: Bool { get }
    var readOnlyReason: String? { get }

    func advance(to time: TimeInterval)
    func readFan(_ index: Int) throws -> FanReading
    func readTemperatures() -> [String: Double]
    func setManual(_ manual: Bool, fan: Int) throws
    func setTarget(_ speed: Double, fan: Int) throws
}

extension FanHardware
{
    func advance(to time: TimeInterval)
    {
    }
}
