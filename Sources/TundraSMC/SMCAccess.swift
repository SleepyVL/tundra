import Foundation

struct SMCInfo: Equatable
{
    var type: String
    var size: Int
}

struct SMCValue: Equatable
{
    var type: String
    var bytes: [UInt8]
}

protocol SMCAccess: AnyObject
{
    var isSimulated: Bool { get }

    func advance(to time: TimeInterval)
    func info(_ key: String) throws -> SMCInfo
    func read(_ key: String) throws -> SMCValue
    func write(_ key: String, type: String, bytes: [UInt8]) throws
    func keys() throws -> [String]
}

extension SMCAccess
{
    var isSimulated: Bool
    {
        false
    }

    func advance(to time: TimeInterval)
    {
    }

    func patiently<Answer>(_ body: () throws -> Answer) throws -> Answer
    {
        for _ in 0..<2
        {
            do
            {
                return try body()
            }
            catch let error as HardwareError where error.kind == .noSuchKey
            {
                throw error
            }
            catch
            {
                continue
            }
        }
        return try body()
    }

    func infoIfPresent(_ key: String) throws -> SMCInfo?
    {
        do
        {
            return try patiently { try info(key) }
        }
        catch let error as HardwareError where error.kind == .noSuchKey
        {
            return nil
        }
    }

    func wholeList(_ count: Int, _ key: (Int) throws -> String) throws -> [String]
    {
        try (0..<count).map { place in try patiently { try key(place) } }
    }

    func number(_ key: String) throws -> Double
    {
        let value = try read(key)
        guard let number = SMCNumber.decode(value) else
        {
            throw HardwareError(text: "\(key) did not hold a number.")
        }
        return number
    }
}

enum SMCNumber
{
    static let float = SMCInfo(type: "flt ", size: 4)
    static let fixedPoint = SMCInfo(type: "fpe2", size: 2)
    static let byte = SMCInfo(type: "ui8 ", size: 1)
    static let word = SMCInfo(type: "ui16", size: 2)
    static let temperature = SMCInfo(type: "sp78", size: 2)

    static func decode(_ value: SMCValue) -> Double?
    {
        decode(type: value.type, bytes: value.bytes)
    }

    static func decode(type: String, bytes: [UInt8]) -> Double?
    {
        switch SMCInfo(type: type, size: bytes.count)
        {
        case float:
            let bits = bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        case temperature:
            return Double(Int16(bitPattern: wordValue(bytes))) / 256
        case fixedPoint:
            return Double(wordValue(bytes)) / 4
        case word:
            return Double(wordValue(bytes))
        case byte:
            return Double(bytes[0])
        default:
            return nil
        }
    }

    static func wordValue(_ bytes: [UInt8]) -> UInt16
    {
        bytes.reduce(0) { $0 << 8 | UInt16($1) }
    }

    static func wordBytes(_ value: UInt16) -> [UInt8]
    {
        [UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    static func floatBytes(_ value: Double) -> [UInt8]
    {
        withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { Array($0) }
    }

    static func fixedPointBytes(_ value: Double) -> [UInt8]?
    {
        let quarters = (value * 4).rounded()
        guard quarters.isFinite, quarters >= 0, quarters <= Double(UInt16.max) else
        {
            return nil
        }
        return wordBytes(UInt16(quarters))
    }
}
