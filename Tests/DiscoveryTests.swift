import Foundation

final class RecordedSMC: SMCAccess
{
    private var values: [String: SMCValue] = [:]
    private(set) var writes = 0

    init(_ path: String)
    {
        let text = String(decoding: FileManager.default.contents(atPath: path) ?? Data(), as: UTF8.self)
        for line in text.split(separator: "\n").dropFirst()
        {
            let key = String(line.prefix(4))
            let type = String(line.dropFirst(5).prefix(4))
            let words = line.dropFirst(9).split(separator: " ")
            guard let size = words.first.flatMap({ Int($0) }), let shown = words.last else
            {
                continue
            }
            var bytes = [UInt8](repeating: 0, count: size)
            if let number = Double(shown), type == "flt " || type == "sp78"
            {
                bytes = type == "flt " ? SMCNumber.floatBytes(number) : SMCNumber.wordBytes(UInt16(bitPattern: Int16(number * 256)))
            }
            else if type == "ui8 "
            {
                bytes = [UInt8(shown, radix: 16) ?? 0]
            }
            values[key] = SMCValue(type: type, bytes: bytes)
        }
    }

    func info(_ key: String) throws -> SMCInfo
    {
        let value = try read(key)
        return SMCInfo(type: value.type, size: value.bytes.count)
    }

    func read(_ key: String) throws -> SMCValue
    {
        guard let value = values[key] else
        {
            throw HardwareError(text: "no \(key)", kind: .noSuchKey)
        }
        return value
    }

    func write(_ key: String, type: String, bytes: [UInt8]) throws
    {
        writes += 1
    }

    func keys() throws -> [String]
    {
        Array(values.keys)
    }
}

@MainActor
func discoveryTests()
{
    test("real key list, 16-inch 2019: every sensor of version 1.0 with the same names")
    {
        let smc = RecordedSMC("docs/smc-keys-macbookpro16-1.txt")
        let mac = try MacFans(smc: smc, model: "MacBookPro16,1", isRoot: true, hasBattery: true)
        expectEqual(mac.readOnlyReason, nil)
        expectEqual(mac.abilities.fanCount, 2)
        expectEqual(mac.abilities.beyondCeiling, 7500)
        expectEqual(mac.abilities.heat, .intel)
        expect(!mac.abilities.movesTogether)
        expectEqual(mac.abilities.sensors, Sensor.intel.filter { $0.key != "TC0C" })
        let fan = try mac.readFan(1)
        expectEqual(fan.limits, FanLimits(minimum: 1700, maximum: 5200))
        expect(!fan.isManual)
        let temperatures = mac.readTemperatures()
        expectEqual(temperatures[Sensor.hottestCore.id], 90)
        expect(temperatures["processor-tc0t"] == nil, "-0.02 is not a temperature")
    }

    test("real key list, M5 Pro: cores and graphics are found, unknown ones are left out")
    {
        let smc = RecordedSMC("docs/smc-keys-mac17-9.txt")
        let mac = try MacFans(smc: smc, model: "Mac17,9", isRoot: true, hasBattery: true)
        expectEqual(mac.readOnlyReason, nil)
        expectEqual(mac.abilities.fanCount, 2)
        expectEqual(mac.abilities.beyondCeiling, nil)
        expectEqual(mac.abilities.heat, .appleSilicon)
        expect(!mac.abilities.movesTogether)
        expectEqual(try mac.readFan(0).limits, FanLimits(minimum: 2317, maximum: 7826))

        let sensors = mac.abilities.sensors
        expectEqual(sensors.first?.id, Sensor.hottestCore.id)
        expectEqual(sensors.filter { $0.name.hasPrefix("Core sensor") }.count, 31)
        expectEqual(sensors.filter { $0.name.hasPrefix("Graphics sensor") }.count, 42)
        expectEqual(Set(sensors.map(\.id)).count, sensors.count)
        expectEqual(Set(sensors.map(\.name)).count, sensors.count)
        for unknown in ["TPD0", "TVD0", "TTPD", "TCHP", "Tm00", "Ts00", "Tz11", "TG0B", "Ta00"]
        {
            expect(!sensors.contains { $0.key == unknown }, unknown)
        }

        let temperatures = mac.readTemperatures()
        expectEqual(temperatures[Sensor.hottestCore.id].map { ($0 * 100).rounded() }, 9061)
        expectEqual(temperatures[Sensor.graphicsHottest.id].map { ($0 * 100).rounded() }, 7341)
        expect(temperatures["found-TfCB"] == nil, "0 is not a temperature")
        expectEqual(smc.writes, 0)
    }

    test("sensors: one that wakes up later appears, and one that dozes off keeps its place")
    {
        let bench = Bench(plainSettings(.automatic, fans: 2), mac: .m5)
        bench.fans.fixedTemperatures["Tp04"] = 0
        bench.round(3)
        @MainActor func value() -> SensorValue? { bench.controller.status().sensors.first { $0.id == "found-Tp04" } }
        expect(value() == nil, "never seen working")
        bench.fans.fixedTemperatures["Tp04"] = 55
        bench.round()
        expectEqual(value()?.celsius, 55)
        bench.fans.fixedTemperatures["Tp04"] = 0
        bench.round()
        expect(value() != nil && value()?.celsius == nil)
    }

    test("sensors: raw keys and sensors that were not found cannot be chosen")
    {
        let bench = Bench(plainSettings(.automatic, fans: 2), mac: .m5)
        for id in ["Tp00", "F0Tg", "found-F0Tg", "found-TVD0", "graphics-card", ""]
        {
            let plan = FanPlan(curve: FanCurve(sensor: id))
            expect((try? bench.controller.apply(TundraSettings(mode: .custom, fans: [plan, plan]))) == nil, id)
        }
        let plan = FanPlan(curve: FanCurve(sensor: "found-Tp00"))
        try bench.controller.apply(TundraSettings(mode: .custom, fans: [plan, plan]))
    }

    test("sensors: a round reads tens of keys, not hundreds")
    {
        for mac in PretendMac.allCases
        {
            let smc = PretendSMC(mac)
            let controller = FanController(hardware: try smc.asMac())
            controller.round(now: 0)
            let before = smc.readCount
            controller.round(now: 1)
            expect(smc.readCount - before < 110, "\(mac.rawValue) \(smc.readCount - before)")
        }
    }

    test("starting up: a busy moment is tried again, a lasting one is an error and never \"no fan\"")
    {
        for key in ["FNum", "F0Md", "F1Mn", "TCMX"]
        {
            let smc = PretendSMC(.intel)
            smc.passingErrors[key] = 2
            let mac = try smc.asMac()
            expectEqual(mac.readOnlyReason, nil, key)
            expectEqual(mac.sensorProblem, nil, key)
        }
        for key in ["FNum", "F0Md", "F1Mn"]
        {
            let smc = PretendSMC(.intel)
            smc.passingErrors[key] = 1000
            expect((try? smc.asMac()) == nil, key)
        }
        let listless = PretendSMC(.m5)
        listless.passingErrors["#KEY"] = 1000
        let mac = try listless.asMac()
        expect(mac.sensorProblem != nil && mac.readOnlyReason == nil, "the fans can still be given back")
    }

    test("smc: old fixed point speeds and two byte numbers")
    {
        expectEqual(SMCNumber.decode(type: "fpe2", bytes: [0x1F, 0x40]), 2000)
        expectEqual(SMCNumber.decode(type: "fpe2", bytes: [0x60, 0x33]), 6156.75)
        expectEqual(SMCNumber.fixedPointBytes(2000) ?? [], [0x1F, 0x40])
        expectEqual(SMCNumber.fixedPointBytes(6156.75) ?? [], [0x60, 0x33])
        for impossible in [-1, 16_384, 1e300, .nan, .infinity]
        {
            expect(SMCNumber.fixedPointBytes(impossible) == nil, "\(impossible)")
        }
        expectEqual(SMCNumber.decode(type: "ui16", bytes: [0x01, 0x02]), 258)
        expectEqual(SMCNumber.wordBytes(258), [0x01, 0x02])
    }
}

@MainActor
func compatibilityTests()
{
    let oldFile = """
    {
      "settings" : {
        "beyondSpeed" : 7200,
        "fans" : [
          { "curve" : { "fullTemperature" : 88, "sensor" : "graphics-card", "startTemperature" : 52 }, "fixedSpeed" : 3500, "kind" : "curve" },
          { "curve" : { "fullTemperature" : 90, "sensor" : "processor-hottest-core", "startTemperature" : 55 }, "fixedSpeed" : 4100, "kind" : "fixed" }
        ],
        "mode" : "beyondLimit"
      },
      "version" : 1
    }
    """

    test("settings of version 1.0 load as they were on the Mac they were made for")
    {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let file = SettingsFile(path: "\(folder)/settings.json")
        try Data(oldFile.utf8).write(to: URL(fileURLWithPath: file.path))
        guard case .found(let settings) = file.load(for: try PretendSMC(.intel).asMac().abilities) else
        {
            return expect(false, "not found")
        }
        expectEqual(settings.mode, .beyondLimit)
        expectEqual(settings.beyondSpeed, 7200)
        expectEqual(settings.fans[0].curve.sensor, "graphics-card")
        expectEqual(settings.fans[1].fixedSpeed, 4100)
    }

    test("settings from another Mac keep what fits, and are never guessed at")
    {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let file = SettingsFile(path: "\(folder)/settings.json")
        try file.save(TundraSettings(mode: .beyondLimit, fans: [fixedPlan(3100), fixedPlan(3200)]))
        expectEqual(file.load(for: try PretendSMC(.oneFan).asMac().abilities), .found(TundraSettings(fans: [fixedPlan(3100)])))
        expectEqual(file.load(for: try PretendSMC(.m5).asMac().abilities), .found(TundraSettings(fans: [fixedPlan(3100), fixedPlan(3200)])))
        expectEqual(file.load(for: try PretendSMC(.noFan).asMac().abilities), .found(TundraSettings(fans: [])))

        try file.save(TundraSettings(mode: .custom, fans: [fixedPlan(3100)]))
        expectEqual(file.load(for: .measured), .found(TundraSettings(mode: .custom, fans: [fixedPlan(3100), FanPlan()])))

        try Data(oldFile.utf8).write(to: URL(fileURLWithPath: file.path))
        expectEqual(file.load(for: try PretendSMC(.m5).asMac().abilities), .damaged, "this Mac has no graphics card sensor")
    }

    test("the app understands a helper of version 1.0 well enough to ask for an update")
    {
        let answer = """
        {"ok":true,"status":{"canWrite":true,"fans":[{"isManual":false,"limits":{"maximum":5616,"minimum":1836},"speed":2200,"target":2200},\
        {"isManual":false,"limits":{"maximum":5200,"minimum":1700},"speed":2040,"target":2040}],"helperVersion":"1.0","isPaused":false,\
        "isSimulated":false,"secondsSinceRound":0.4,"sensors":[{"celsius":61.5,"id":"processor-hottest-core"},{"celsius":30,"id":"battery-hottest"}],\
        "settings":{"beyondSpeed":7500,"fans":[{"curve":{"fullTemperature":90,"sensor":"processor-hottest-core","startTemperature":55},"fixedSpeed":3500,"kind":"curve"},\
        {"curve":{"fullTemperature":90,"sensor":"processor-hottest-core","startTemperature":55},"fixedSpeed":3500,"kind":"curve"}],"mode":"automatic"},"warnings":[]},"version":1}
        """
        let status = try JSONDecoder().decode(Reply.self, from: Data(answer.utf8)).status
        expectEqual(status?.helperVersion, "1.0")
        expectEqual(status?.isFromOldHelper, true)
        expectEqual(status?.modes, FanMode.allCases)
        expectEqual(status?.beyondCeiling, 7500)
        expectEqual(status?.knownSensors.map(\.name), ["Hottest core", "Battery"])
        expectEqual(status?.temperature(.hottestCore), 61.5)
    }

    test("the longest status, an M5 with every sensor, is far below what the app will read")
    {
        let bench = Bench(plainSettings(.automatic, fans: 2), mac: .m5)
        bench.round()
        let status = bench.controller.status()
        expect(status.sensors.count > 80, "\(status.sensors.count)")
        expect(try! Message.line(Reply(ok: true, status: status)).count < 32 * 1024)
    }

    test("app: on a Mac without a fan the menu bar shows a temperature whatever was chosen")
    {
        let status = LocalReader { try PretendSMC(.noFan).asMac(isRoot: false) }.readNow()
        expectEqual(status?.isFromOldHelper, false)
        let temperature = TemperatureUnit.celsius.text(status?.temperature(.hottestCore))
        for content in [MenuBarContent.both, .temperature, .speed]
        {
            expectEqual(content.text(for: status, unit: .celsius), temperature)
        }
        expectEqual(MenuBarContent.iconOnly.text(for: status, unit: .celsius), "")
        expectEqual(MenuBarContent.choices(hasFans: false), [.temperature, .iconOnly])
        expectEqual(MenuBarContent.choices(hasFans: true), MenuBarContent.allCases)
    }

    test("app: symbols that an older macOS does not have are swapped for ones it does")
    {
        let monterey: Set<String> = ["fanblades", "fanblades.fill", "exclamationmark.circle", "thermometer", "thermometer.sun.fill", "gearshape"]
        for name in ["fan", "fan.fill", "fan.slash", "thermometer.medium", "thermometer.high", "gearshape"]
        {
            expect(monterey.contains(Symbol.name(name) { monterey.contains($0) }), name)
        }
        expectEqual(Symbol.name("fan"), "fan")
    }
}
