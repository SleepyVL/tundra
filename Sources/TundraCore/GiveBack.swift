protocol FanReturning: AnyObject
{
    var fanCount: Int { get }
    var movesTogether: Bool { get }
    var mayGiveBack: Bool { get }
    var mustStopHolding: Bool { get }

    func isManual(_ fan: Int) throws -> Bool
    func letGo(_ fan: Int) throws
    func isHoldingOffMacOS() -> Bool
    func holdOffMacOS() throws
    func stopHoldingOffMacOS() throws
}

struct GiveBack
{
    enum Outcome: Equatable
    {
        case done
        case waiting
        case unseen
        case failed
    }

    static let tries = 5

    private(set) var taken: Set<Int> = []

    static func time(for hardware: FanReturning) -> Double
    {
        hardware.movesTogether ? 10 : 3
    }

    mutating func took(_ fan: Int)
    {
        taken.insert(fan)
    }

    mutating func release(_ fan: Int, on hardware: FanReturning) throws
    {
        try hardware.letGo(fan)
        taken.remove(fan)
    }

    mutating func attempt(on hardware: FanReturning, mayHold: Bool = true, isLastTry: Bool = false) -> Outcome
    {
        var outcome = Outcome.failed
        for _ in 0..<Self.tries where outcome == .failed
        {
            outcome = tryOnce(on: hardware, mayHold: mayHold && !isLastTry)
        }
        if isLastTry && outcome != .done
        {
            Self.lastAct(on: hardware)
            return .failed
        }
        return outcome
    }

    private static func lastAct(on hardware: FanReturning)
    {
        for _ in 0..<tries where hardware.mustStopHolding
        {
            try? hardware.stopHoldingOffMacOS()
        }
    }

    private mutating func tryOnce(on hardware: FanReturning, mayHold: Bool) -> Outcome
    {
        var areAllBack = true
        var isAccepted = true
        var mayBeManual = false
        var isRefusing = false
        for fan in 0..<hardware.fanCount
        {
            var isWritten = true
            var isRefused = false
            if taken.contains(fan) || (try? hardware.isManual(fan)) != false
            {
                do
                {
                    try hardware.letGo(fan)
                }
                catch
                {
                    isWritten = false
                    isRefused = (error as? HardwareError)?.kind == .refused
                }
            }
            let isManual = try? hardware.isManual(fan)
            let belongsToMacOS = !taken.contains(fan) || (isRefused && hardware.movesTogether && !hardware.isHoldingOffMacOS())
            if isManual == false && (isWritten || belongsToMacOS)
            {
                taken.remove(fan)
                continue
            }
            areAllBack = false
            isAccepted = isAccepted && isWritten && isManual != nil
            mayBeManual = mayBeManual || isManual != nil || !isWritten
            isRefusing = isRefusing || isRefused
        }

        guard hardware.movesTogether else
        {
            return areAllBack ? .done : isAccepted ? .unseen : .failed
        }
        if !mayBeManual
        {
            if hardware.mustStopHolding
            {
                isAccepted = isAccepted && (try? hardware.stopHoldingOffMacOS()) != nil
            }
            return areAllBack && !hardware.mustStopHolding ? .done : isAccepted ? .unseen : .failed
        }
        guard isRefusing else
        {
            return isAccepted ? .unseen : .failed
        }
        if !hardware.isHoldingOffMacOS()
        {
            guard mayHold, (try? hardware.holdOffMacOS()) != nil else
            {
                return .failed
            }
        }
        return .waiting
    }
}
