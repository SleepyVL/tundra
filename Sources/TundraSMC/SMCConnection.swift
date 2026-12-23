import Foundation
import IOKit

final class SMCConnection: SMCAccess
{
    private enum Offset
    {
        static let key = 0
        static let infoSize = 28
        static let infoType = 32
        static let result = 40
        static let command = 42
        static let index = 44
        static let bytes = 48
        static let total = 80
    }

    private enum Command: UInt8
    {
        case read = 5
        case write = 6
        case keyAtIndex = 8
        case keyInfo = 9
    }

    private static let selector: UInt32 = 2
    private static let mostBytes = 32
    private static let refused: UInt8 = 0x82
    private static let noSuchKey: UInt8 = 0x84

    private let connection: io_connect_t
    private var knownKeys: [String: SMCInfo] = [:]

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

    func read(_ key: String) throws -> SMCValue
    {
        let info = try info(key)
        var block = try Self.block(key, .read)
        Self.put(UInt32(info.size), at: Offset.infoSize, in: &block)
        let answer = try call(block, key: key)
        return SMCValue(type: info.type, bytes: Array(answer[Offset.bytes..<Offset.bytes + info.size]))
    }

    func write(_ key: String, type: String, bytes: [UInt8]) throws
    {
        guard try info(key) == SMCInfo(type: type, size: bytes.count) else
        {
            throw HardwareError(text: "\(key) is not the kind of value expected.")
        }
        var block = try Self.block(key, .write)
        Self.put(UInt32(bytes.count), at: Offset.infoSize, in: &block)
        block.replaceSubrange(Offset.bytes..<Offset.bytes + bytes.count, with: bytes)
        _ = try call(block, key: key)
    }

    func info(_ key: String) throws -> SMCInfo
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
        let info = SMCInfo(type: Self.letters(at: Offset.infoType, in: answer), size: Int(size))
        knownKeys[key] = info
        return info
    }

    func keys() throws -> [String]
    {
        let count = try read("#KEY").bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return try wholeList(Int(count))
        { index in
            var block = [UInt8](repeating: 0, count: Offset.total)
            block[Offset.command] = Command.keyAtIndex.rawValue
            Self.put(UInt32(index), at: Offset.index, in: &block)
            return Self.letters(at: Offset.key, in: try call(block, key: "key number \(index)"))
        }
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
            throw Self.error(for: answer[Offset.result], key: key)
        }
        return answer
    }

    private static func error(for result: UInt8, key: String) -> HardwareError
    {
        switch result
        {
        case refused:
            return HardwareError(text: "The SMC refused \(key) for now.", kind: .refused)
        case noSuchKey:
            return HardwareError(text: "This Mac has no \(key).", kind: .noSuchKey)
        default:
            return HardwareError(text: "The SMC could not do \(key) (\(String(result, radix: 16))).")
        }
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

    private static func letters(at offset: Int, in block: [UInt8]) -> String
    {
        let code = number(at: offset, in: block)
        return String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }

    private static func number(at offset: Int, in block: [UInt8]) -> UInt32
    {
        block.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}
