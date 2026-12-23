import Foundation

enum Wire
{
    static let version = 1
    static let longestLine = 16 * 1024
    static let socketPath = "/var/run/uk.stewart.tundra.sock"
}

struct Request: Codable, Equatable, Sendable
{
    enum Kind: String, Codable, Sendable
    {
        case status
        case set
    }

    var version = Wire.version
    var request: Kind
    var settings: TundraSettings?
}

struct Reply: Codable, Equatable, Sendable
{
    var version = Wire.version
    var ok: Bool
    var error: String?
    var status: HelperStatus?
}

struct FanStatus: Codable, Equatable, Sendable
{
    var speed: Double?
    var target: Double?
    var isManual: Bool?
    var limits: FanLimits?
}

struct SensorValue: Codable, Equatable, Identifiable, Sendable
{
    var id: String
    var name: String?
    var group: SensorGroup?
    var celsius: Double?
}

struct Offer: Codable, Equatable, Sendable
{
    var beyondCeiling: Double?
}

struct Warning: Codable, Equatable, Sendable
{
    enum Kind: String, Codable, Sendable
    {
        case waiting
        case heatProtection
        case sensorLost
        case writeFailed
        case otherProgram
        case noProcessorReading
        case readOnly
        case settingsFile
    }

    var kind: Kind
    var fan: Int?
    var text: String
}

struct HelperStatus: Codable, Equatable, Sendable
{
    var helperVersion: String
    var isSimulated: Bool
    var canWrite: Bool
    var isPaused: Bool
    var secondsSinceRound: Double
    var offer: Offer?
    var settings: TundraSettings
    var fans: [FanStatus]
    var sensors: [SensorValue]
    var warnings: [Warning]

    var beyondCeiling: Double?
    {
        guard let offer else
        {
            return canWrite ? Limits.measuredCeilings.values.max() : nil
        }
        return offer.beyondCeiling
    }

    var modes: [FanMode]
    {
        guard !fans.isEmpty else
        {
            return []
        }
        return FanMode.allCases.filter { $0 != .beyondLimit || beyondCeiling != nil }
    }

    var knownSensors: [Sensor]
    {
        sensors.compactMap
        { value in
            guard let name = value.name, let group = value.group else
            {
                return Sensor.intel.first { $0.id == value.id }
            }
            return Sensor(value.id, nil, name, group)
        }
    }

    func temperature(_ id: String) -> Double?
    {
        sensors.first { $0.id == id }?.celsius
    }

    func temperature(_ sensor: Sensor) -> Double?
    {
        temperature(sensor.id)
    }
}

enum MessageProblem: Error, Equatable
{
    case unreadable
    case wrongVersion(Int)
    case missingSettings

    var text: String
    {
        switch self
        {
        case .unreadable:
            return "That was not a message Tundra understands."
        case .wrongVersion(let version):
            return "Message version \(version) is not supported, this helper speaks version \(Wire.version)."
        case .missingSettings:
            return "A set message needs a settings object."
        }
    }
}

enum Message
{
    private struct VersionOnly: Decodable
    {
        var version: Int
    }

    static func decodeRequest(_ line: Data) throws -> Request
    {
        guard let header = try? JSONDecoder().decode(VersionOnly.self, from: line) else
        {
            throw MessageProblem.unreadable
        }
        guard header.version == Wire.version else
        {
            throw MessageProblem.wrongVersion(header.version)
        }
        guard let request = try? JSONDecoder().decode(Request.self, from: line) else
        {
            throw MessageProblem.unreadable
        }
        if request.request == .set && request.settings == nil
        {
            throw MessageProblem.missingSettings
        }
        return request
    }

    static func line<T: Encodable>(_ message: T) throws -> Data
    {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(message) + Data([UInt8(ascii: "\n")])
    }
}

struct LineBuffer
{
    struct TooLong: Error
    {
    }

    private var waiting = Data()

    mutating func add(_ bytes: Data) throws -> [Data]
    {
        waiting.append(bytes)
        var lines: [Data] = []
        while let end = waiting.firstIndex(of: UInt8(ascii: "\n"))
        {
            let line = Data(waiting[waiting.startIndex..<end])
            waiting = Data(waiting[waiting.index(after: end)...])
            guard line.count <= Wire.longestLine else
            {
                throw TooLong()
            }
            lines.append(line)
        }
        guard waiting.count <= Wire.longestLine else
        {
            throw TooLong()
        }
        return lines
    }
}
