struct FoundSensors
{
    var isAppleSilicon: Bool
    var list: [Sensor]
    var cores: [String]
    var graphics: [String]

    private static let coreLetters = ["Tp", "Te", "Tf"]
    private static let graphicsLetters = ["Tg"]

    static func look(in smc: SMCAccess) throws -> FoundSensors
    {
        let intel = try Sensor.intel.filter { try isTemperature($0.key, in: smc) }
        let intelCores = intel.filter { Sensor.intelCores.contains($0) }
        let isIntel = try (intelCores + [.hottestCore]).contains { try info($0.key, in: smc) == SMCNumber.temperature }
        let hottest = Sensor(Sensor.hottestCore.id, intel.contains(.hottestCore) ? Sensor.hottestCore.key : nil,
                             Sensor.hottestCore.name, .processor)
        if !isIntel, let apple = try lookForAppleSilicon(in: smc, hottest: hottest)
        {
            return apple
        }
        return FoundSensors(isAppleSilicon: false,
                            list: [hottest] + intel.filter { $0 != .hottestCore },
                            cores: intelCores.map(\.id),
                            graphics: [])
    }

    private static func lookForAppleSilicon(in smc: SMCAccess, hottest: Sensor) throws -> FoundSensors?
    {
        let keys = try smc.patiently { try smc.keys() }.sorted()
        let cores = numbered(try keys.filter { try starts($0, with: coreLetters, in: smc) }, "Core sensor", .processor)
        guard !cores.isEmpty else
        {
            return nil
        }
        let graphics = numbered(try keys.filter { try starts($0, with: graphicsLetters, in: smc) }, "Graphics sensor", .graphics)
        let named = try Sensor.appleSilicon.filter { try isTemperature($0.key, in: smc) }
        return FoundSensors(isAppleSilicon: true,
                            list: [hottest] + cores + (graphics.isEmpty ? [] : [.graphicsHottest]) + graphics + named,
                            cores: cores.map(\.id),
                            graphics: graphics.map(\.id))
    }

    private static func numbered(_ keys: [String], _ name: String, _ group: SensorGroup) -> [Sensor]
    {
        keys.enumerated().map { Sensor("found-\($1)", $1, "\(name) \($0 + 1)", group) }
    }

    private static func starts(_ key: String, with letters: [String], in smc: SMCAccess) throws -> Bool
    {
        try letters.contains { key.hasPrefix($0) } && isTemperature(key, in: smc)
    }

    private static func isTemperature(_ key: String?, in smc: SMCAccess) throws -> Bool
    {
        let info = try info(key, in: smc)
        return info == SMCNumber.float || info == SMCNumber.temperature
    }

    private static func info(_ key: String?, in smc: SMCAccess) throws -> SMCInfo?
    {
        try key.flatMap { try smc.infoIfPresent($0) }
    }
}
