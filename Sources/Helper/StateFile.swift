import Foundation

struct SimulatedState: Codable, Equatable
{
    struct Fan: Codable, Equatable
    {
        var isManual: Bool
        var target: Double
        var speed: Double
    }

    var fans: [Fan]
    var writeCount: Int
    var isHoldingOffMacOS: Bool
}

enum StateFile
{
    static func write(_ smc: PretendSMC, to path: String)
    {
        let state = SimulatedState(fans: smc.fans.map { .init(isManual: $0.isManual, target: $0.target, speed: $0.speed.rounded()) },
                                   writeCount: smc.writes.count,
                                   isHoldingOffMacOS: smc.hold != 0)
        try? JSONEncoder().encode(state).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    static func read(_ path: String) -> SimulatedState?
    {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(SimulatedState.self, from: $0) }
    }
}
