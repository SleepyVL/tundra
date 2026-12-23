import Foundation
import IOKit

final class SMCConnection
{
    struct Value
    {
        var type: String
        var bytes: [UInt8]
    }

    private enum Offset
    {
        static let key = 0
        static let infoSize = 28
        static let infoType = 32
        static let result = 40
        static let command = 42
        static let bytes = 48
        static let total = 80
    }

    private enum Command: UInt8
    {
        case read = 5
        case write = 6
        case keyInfo = 9
    }

    private static let selector: UInt32 = 2
    private static let mostBytes = 32

    private let connection: io_connect_t
    private var knownKeys: [String: (size: UInt32, type: String)] = [:]

    init() throws
    {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else
        {
            throw HardwareError(text: "This Mac has no AppleSMC.")
        }
        defer
        {
            IOObjectRelease(service)
        }
        var opened: io_connect_t = 0
        let result = IOServiceOpen(service, mach_task_self_, 0, &opened)
        guard result == KERN_SUCCESS else
        {
            throw HardwareError(text: "Could not open the SMC (\(String(result, radix: 16))).")
        }
        connection = opened
    }

    deinit
    {
        IOServiceClose(connection)
    }

    func read(_ key: String) throws -> Value
    {
        let info = try keyInfo(key)
        var block = try Self.block(key, .read)
        Self.put(info.size, at: Offset.infoSize, in: &block)
        let answer = try call(block, key: key)
        return Value(type: info.type, bytes: Array(answer[Offset.bytes..<Offset.bytes + Int(info.size)]))
    }

    func write(_ key: String, type: String, bytes: [UInt8]) throws
    {
        let info = try keyInfo(key)
        guard info.type == type, Int(info.size) == bytes.count else
        {
            throw HardwareError(text: "\(key) is not the kind of value expected.")
        }
        var block = try Self.block(key, .write)
        Self.put(info.size, at: Offset.infoSize, in: &block)
        block.replaceSubrange(Offset.bytes..<Offset.bytes + bytes.count, with: bytes)
        _ = try call(block, key: key)
    }

    private func keyInfo(_ key: String) throws -> (size: UInt32, type: String)
    {
        if let known = knownKeys[key]
        {
            return known
        }
        let answer = try call(Self.block(key, .keyInfo), key: key)
        let size = Self.number(at: Offset.infoSize, in: answer)
        guard size > 0, size <= Self.mostBytes else
        {
            throw HardwareError(text: "\(key) has an impossible size.")
        }
        let code = Self.number(at: Offset.infoType, in: answer)
        let letters = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        let info = (size: size, type: String(decoding: letters, as: UTF8.self))
        knownKeys[key] = info
        return info
    }

    private func call(_ block: [UInt8], key: String) throws -> [UInt8]
    {
        var answer = [UInt8](repeating: 0, count: Offset.total)
        var size = answer.count
        let result = IOConnectCallStructMethod(connection, Self.selector, block, block.count, &answer, &size)
        guard result == KERN_SUCCESS, size == Offset.total else
        {
            throw HardwareError(text: "The SMC call for \(key) failed (\(String(result, radix: 16))).")
        }
        guard answer[Offset.result] == 0 else
        {
            throw HardwareError(text: "The SMC refused \(key) (\(String(answer[Offset.result], radix: 16))).")
        }
        return answer
    }

    private static func block(_ key: String, _ command: Command) throws -> [UInt8]
    {
        let letters = Array(key.utf8)
        guard letters.count == 4 else
        {
            throw HardwareError(text: "\(key) is not an SMC key.")
        }
        var block = [UInt8](repeating: 0, count: Offset.total)
        put(letters.reduce(0) { $0 << 8 | UInt32($1) }, at: Offset.key, in: &block)
        block[Offset.command] = command.rawValue
        return block
    }

    private static func put(_ number: UInt32, at offset: Int, in block: inout [UInt8])
    {
        withUnsafeBytes(of: number)
        { bytes in
            block.replaceSubrange(offset..<offset + 4, with: bytes)
        }
    }

    private static func number(at offset: Int, in block: [UInt8]) -> UInt32
    {
        block.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}

enum SMCNumber
{
    static func decode(type: String, bytes: [UInt8]) -> Double?
    {
        switch (type, bytes.count)
        {
        case ("flt ", 4):
            let bits = bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            let value = Double(Float(bitPattern: UInt32(littleEndian: bits)))
            return value.isFinite ? value : nil
        case ("sp78", 2):
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case ("ui8 ", 1):
            return Double(bytes[0])
        default:
            return nil
        }
    }

    static func floatBytes(_ value: Double) -> [UInt8]
    {
        withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { Array($0) }
    }
}
