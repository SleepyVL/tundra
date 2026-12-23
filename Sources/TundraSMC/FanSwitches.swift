import Foundation

final class FanSwitches: FanReturning
{
    private enum Switch: Equatable
    {
        case mode(String)
        case bit
    }

    private enum Key
    {
        static let count = "FNum"
        static let bits = "FS! "
        static let hold = "Ftst"
    }

    static let mostFans = 10
    private static let manual: UInt8 = 1

    let smc: SMCAccess
    let isRoot: Bool
    let countSaid: Int
    let movesTogether: Bool
    let problem: HardwareError?

    private let switches: [Switch?]
    private var hasHeldOff = false

    init(smc: SMCAccess, isRoot: Bool)
    {
        self.smc = smc
        self.isRoot = isRoot
        var problem: HardwareError?
        func attempt<Answer>(_ body: () throws -> Answer) -> Answer?
        {
            do
            {
                return try body()
            }
            catch
            {
                problem = problem ?? (error as? HardwareError) ?? HardwareError(text: "The SMC did not answer.")
                return nil
            }
        }

        let count = attempt { try Self.countFans(smc) }
        let known = count ?? (0..<Self.mostFans).prefix { (try? smc.infoIfPresent("F\($0)Ac")) != .some(nil) }.count
        countSaid = known
        switches = (0..<min(known, Self.mostFans)).map { fan in attempt { try Self.findSwitch(fan, in: smc) } ?? nil }
        movesTogether = attempt { try smc.infoIfPresent(Key.hold) == SMCNumber.byte } ?? true
        self.problem = problem
    }

    private static func countFans(_ smc: SMCAccess) throws -> Int
    {
        guard try smc.infoIfPresent(Key.count) != nil else
        {
            return 0
        }
        return Int(try smc.patiently { try smc.number(Key.count) })
    }

    private static func findSwitch(_ fan: Int, in smc: SMCAccess) throws -> Switch?
    {
        if let name = try ["F\(fan)Md", "F\(fan)md"].first(where: { try smc.infoIfPresent($0) == SMCNumber.byte })
        {
            return .mode(name)
        }
        return try smc.infoIfPresent(Key.bits) == SMCNumber.word ? .bit : nil
    }

    var fanCount: Int
    {
        switches.count
    }

    var mayGiveBack: Bool
    {
        isRoot && switches.contains { $0 != nil }
    }

    func isKnown(_ fan: Int) -> Bool
    {
        switches.indices.contains(fan) && switches[fan] != nil
    }

    func advance(to time: TimeInterval)
    {
        smc.advance(to: time)
    }

    func isManual(_ fan: Int) throws -> Bool
    {
        switch switches[fan]
        {
        case .mode(let key):
            return try smc.read(key).bytes == [Self.manual]
        case .bit:
            return try bits() & Self.bit(fan) != 0
        case nil:
            return false
        }
    }

    func setManual(_ manual: Bool, fan: Int) throws
    {
        try checkRoot()
        guard switches.indices.contains(fan) else
        {
            throw HardwareError(text: "There is no such fan.")
        }
        switch switches[fan]
        {
        case .mode(let key):
            try smc.write(key, type: SMCNumber.byte.type, bytes: [manual ? Self.manual : 0])
        case .bit:
            let old = try bits()
            let new = manual ? old | Self.bit(fan) : old & ~Self.bit(fan)
            try smc.write(Key.bits, type: SMCNumber.word.type, bytes: SMCNumber.wordBytes(new))
        case nil:
            throw HardwareError(text: "Tundra does not know how fan \(fan) is switched.")
        }
    }

    func letGo(_ fan: Int) throws
    {
        try setManual(false, fan: fan)
    }

    var mustStopHolding: Bool
    {
        movesTogether && (hasHeldOff || isHoldingOffMacOS())
    }

    func isHoldingOffMacOS() -> Bool
    {
        movesTogether && (try? smc.read(Key.hold).bytes) != [0]
    }

    func holdOffMacOS() throws
    {
        try writeHold(1)
        hasHeldOff = true
    }

    func stopHoldingOffMacOS() throws
    {
        try writeHold(0)
        hasHeldOff = false
    }

    private func writeHold(_ value: UInt8) throws
    {
        try checkRoot()
        try smc.write(Key.hold, type: SMCNumber.byte.type, bytes: [value])
    }

    private func checkRoot() throws
    {
        guard isRoot else
        {
            throw HardwareError(text: MacFans.notRoot)
        }
    }

    private func bits() throws -> UInt16
    {
        let value = try smc.read(Key.bits)
        guard SMCInfo(type: value.type, size: value.bytes.count) == SMCNumber.word else
        {
            throw HardwareError(text: "\(Key.bits) did not hold a number.")
        }
        return SMCNumber.wordValue(value.bytes)
    }

    private static func bit(_ fan: Int) -> UInt16
    {
        1 << UInt16(fan)
    }
}
