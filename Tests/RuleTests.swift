import Foundation

@MainActor
final class Bench
{
    let fans: PretendSMC
    let controller: FanController
    var now: TimeInterval = 1000
    var otherApp: String?

    init(_ settings: TundraSettings = TundraSettings(), core: Double = 60, mac: PretendMac = .intel,
         prepare: (PretendSMC) -> Void = { _ in })
    {
        var name: () -> String? = { nil }
        fans = PretendSMC(mac)
        prepare(fans)
        controller = FanController(hardware: try! fans.asMac(), otherFanApp: { name() })
        fans.fixedTemperatures[Sensor.hottestCore.id] = core
        name = { [unowned self] in MainActor.assumeIsolated { otherApp } }
        controller.start(with: settings)
    }

    func round(_ count: Int = 1, meanwhile: () -> Void = {})
    {
        for _ in 0..<count
        {
            meanwhile()
            controller.round(now: now)
            now += 1
        }
    }

    var core: Double
    {
        get { fans.fixedTemperatures[Sensor.hottestCore.id] ?? 0 }
        set { fans.fixedTemperatures[Sensor.hottestCore.id] = newValue }
    }

    var targets: [Double] { fans.fans.map(\.target) }
    var manual: [Bool] { fans.fans.map(\.isManual) }
    var warnings: [Warning.Kind] { controller.status().warnings.map(\.kind) }
}

@MainActor
func ruleTests()
{
    test("modes: each one asks for the right speeds")
    {
        let bench = Bench()
        bench.round(3)
        expectEqual(bench.manual, [false, false])

        try bench.controller.apply(TundraSettings(mode: .fullBlast))
        bench.round()
        expectEqual(bench.manual, [true, true])
        expectEqual(bench.targets, [5616, 5200])

        try bench.controller.apply(TundraSettings(mode: .beyondLimit))
        bench.round()
        expectEqual(bench.targets, [7500, 7500])
        try bench.controller.apply(TundraSettings(mode: .beyondLimit, beyondSpeed: 5400))
        bench.round()
        expectEqual(bench.targets, [5616, 5400], "never under a fan's own Apple limit")

        try bench.controller.apply(customSettings(fixedPlan(3000), FanPlan(curve: FanCurve(startTemperature: 50, fullTemperature: 70))))
        bench.round()
        expectEqual(bench.targets, [3000, 3450])

        try bench.controller.apply(TundraSettings())
        bench.round()
        expectEqual(bench.manual, [false, false])
    }

    test("the limits are read from the Mac, not assumed")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.fans.fans[0].limits = FanLimits(minimum: 1500, maximum: 4321)
        bench.round()
        expectEqual(bench.targets, [4321, 5200])
        for nonsense in [FanLimits(minimum: 0, maximum: 0), FanLimits(minimum: 3000, maximum: 2000),
                         FanLimits(minimum: .nan, maximum: 5000), FanLimits(minimum: 1000, maximum: 60000)]
        {
            bench.fans.fans[0].limits = nonsense
            bench.round()
            expectEqual(bench.targets[0], 4321)
        }
    }

    test("a fan whose limits never made sense is left with macOS")
    {
        let bench = Bench(TundraSettings(mode: .beyondLimit))
        bench.fans.fans[1].limits = FanLimits(minimum: .infinity, maximum: .nan)
        bench.round(5)
        expectEqual(bench.manual, [true, false])
    }

    func neverSets(_ fans: PretendSMC, isRoot: Bool = true, lostFans: Set<Int> = [], because words: String) throws
    {
        let mac = try fans.asMac(isRoot: isRoot)
        expect(mac.readOnlyReason?.contains(words) == true, mac.readOnlyReason ?? "it may write")
        for index in fans.fans.indices
        {
            fans.fans[index].isManual = true
        }
        let controller = FanController(hardware: mac)
        controller.start(with: TundraSettings(mode: .fullBlast))
        for second in 0..<10
        {
            controller.round(now: Double(second))
        }
        expect((try? controller.apply(TundraSettings(mode: .fullBlast))) == nil, "settings are refused")
        controller.prepareForSleep()
        controller.wake()
        controller.stop()
        for index in fans.fans.indices
        {
            expect((try? mac.take(index)) == nil && (try? mac.setTarget(5000, fan: index)) == nil)
        }
        if isRoot
        {
            expect(!fans.writes.contains { if case .target = $0 { return true } else { return false } })
            expect(!fans.writes.contains { if case .manual(true, _) = $0 { return true } else { return false } })
            for index in fans.fans.indices where !lostFans.contains(index)
            {
                expect(!fans.fans[index].isManual, "fan \(index) was not given back")
            }
            expectEqual(fans.hold, 0)
        }
        else
        {
            for index in fans.fans.indices
            {
                expect((try? mac.letGo(index)) == nil)
            }
            expect((try? mac.stopHoldingOffMacOS()) == nil && (try? mac.holdOffMacOS()) == nil)
            expectEqual(fans.writes, [])
        }
        let status = controller.status()
        expect(!status.canWrite && status.warnings.map(\.kind) == [.readOnly])
        expect(!status.sensors.isEmpty, "it can still look")
    }

    test("rule 1: a desktop, a fanless Mac or strange fans are never set, only given back, and without root nothing is written")
    {
        for mac in PretendMac.allCases where mac != .desktop && mac != .noFan
        {
            expectEqual(try PretendSMC(mac).asMac().readOnlyReason, nil, mac.rawValue)
            try neverSets(PretendSMC(mac), isRoot: false, because: "root")
        }
        try neverSets(PretendSMC(.desktop), because: "battery")
        try neverSets(PretendSMC(.noFan), because: "no fan")

        let noFanAtAll = PretendSMC(.noFan)
        noFanAtAll.types["FNum"] = SMCNumber.byte
        try neverSets(noFanAtAll, because: "no fan")

        for limits in [FanLimits(minimum: 0, maximum: 5000), FanLimits(minimum: 5000, maximum: 4000),
                       FanLimits(minimum: 1000, maximum: 12001), FanLimits(minimum: .nan, maximum: 5000)]
        {
            let fans = PretendSMC(.m1)
            fans.fans[1].limits = limits
            try neverSets(fans, because: "limits")
        }
        for (key, type) in [("F1Md", nil), ("F1Md", SMCNumber.word), ("F1Tg", nil), ("F1Tg", SMCNumber.temperature)] as [(String, SMCInfo?)]
        {
            let fans = PretendSMC(.intel)
            fans.types[key] = type
            try neverSets(fans, lostFans: key == "F1Md" ? [1] : [], because: "switched")
        }
    }

    test("rule 2: whatever is asked, a fan stays between its minimum and 7,500")
    {
        for speed in [-1e308, -1, 0, 1, 1699, 1701, 7499, 7501, 65535, 1e308]
        {
            let bench = Bench(customSettings(fixedPlan(speed), fixedPlan(speed)))
            bench.round(2)
            expectEqual(bench.targets, [min(max(speed, 1836), 7500), min(max(speed, 1700), 7500)], "\(speed)")
            try bench.controller.apply(TundraSettings(mode: .beyondLimit, beyondSpeed: speed))
            bench.round()
            expect(bench.targets[0] >= 5616 && bench.targets[1] >= 5200 && bench.targets.max()! <= 7500, "\(speed)")
        }
    }

    test("rule 2: bad settings are refused whole and the old ones carry on")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round()
        expect((try? bench.controller.apply(TundraSettings(mode: .beyondLimit, beyondSpeed: .nan))) == nil)
        expect((try? bench.controller.apply(customSettings(FanPlan(curve: FanCurve(sensor: "F0Tg"))))) == nil)
        bench.round()
        expectEqual(bench.controller.settings.mode, .fullBlast)
        expectEqual(bench.targets, [5616, 5200])
    }

    test("rule 3: starting gives the fans back before anything else")
    {
        let fans = PretendSMC()
        fans.fans[0].isManual = true
        fans.fans[1].isManual = true
        let controller = FanController(hardware: try fans.asMac())
        controller.start(with: TundraSettings(mode: .fullBlast))
        expectEqual(fans.writes, [.manual(false, fan: 0), .manual(false, fan: 1)])
        controller.round(now: 0)
        expectEqual(fans.fans.map(\.target), [5616, 5200])
    }

    test("rule 4: stopping gives both fans back, and nothing is written afterwards")
    {
        let bench = Bench(TundraSettings(mode: .beyondLimit))
        bench.round(3)
        expect(bench.controller.stop())
        expectEqual(bench.manual, [false, false])
        bench.fans.forgetWrites()
        bench.round(5)
        expect((try? bench.controller.apply(TundraSettings(mode: .fullBlast))) == nil)
        expectEqual(bench.fans.writes, [])
    }

    test("rule 4: one stuck fan does not keep the other from going back, and is reported")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round(2)
        bench.fans.refusingFans = [0]
        expect(!bench.controller.stop())
        expectEqual(bench.manual, [true, false])
    }

    test("rule 5: a lost sensor holds the speed for 2 rounds, then macOS gets that fan")
    {
        let lost = Sensor.graphicsCard.id
        let bench = Bench(customSettings(FanPlan(curve: FanCurve(sensor: lost, startTemperature: 40, fullTemperature: 80)), fixedPlan(3000)))
        bench.fans.fixedTemperatures[lost] = 60
        bench.round(2)
        let held = bench.targets[0]
        bench.fans.brokenSensors = [lost]
        bench.round(2)
        expectEqual(bench.manual, [true, true])
        expectEqual(bench.targets[0], held)
        expectEqual(bench.warnings, [])
        bench.round()
        expectEqual(bench.manual, [false, true], "only that fan")
        expectEqual(bench.warnings, [.sensorLost])
        expect(bench.controller.status().warnings[0].text.contains("Graphics card"))

        bench.fans.brokenSensors = []
        bench.round(5)
        expectEqual(bench.manual, [false, true])
        try bench.controller.apply(bench.controller.settings)
        bench.round()
        expectEqual(bench.manual, [true, true])
        expectEqual(bench.warnings, [])
    }

    test("rule 5: two bad readings in a row are forgiven, and unreal ones count as bad")
    {
        let sensor = Sensor.battery.id
        let bench = Bench(customSettings(FanPlan(curve: FanCurve(sensor: sensor, startTemperature: 25, fullTemperature: 45)), fixedPlan(3000)))
        for unreal in [0.0, -4, 126, .nan]
        {
            bench.fans.fixedTemperatures[sensor] = 30
            bench.round()
            bench.fans.fixedTemperatures[sensor] = unreal
            bench.round(2)
            expectEqual(bench.warnings, [], "\(unreal)")
        }
        bench.round()
        expectEqual(bench.warnings, [.sensorLost])
    }

    test("rule 5: a curve whose sensor never worked does not take the fan at all")
    {
        let bench = Bench(customSettings(FanPlan(curve: FanCurve(sensor: Sensor.battery.id)), fixedPlan(3000)))
        bench.fans.brokenSensors = [Sensor.battery.id]
        bench.round(5)
        expect(!bench.fans.writes.contains(.manual(true, fan: 0)))
    }

    test("rule 5: three failed writes and that fan goes back, still trying until it does")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round(2)
        try bench.controller.apply(TundraSettings(mode: .beyondLimit))
        bench.fans.refusingFans = [1]
        bench.round(2)
        expectEqual(bench.warnings, [])
        bench.round()
        expectEqual(bench.warnings, [.writeFailed])
        expectEqual(bench.manual, [true, true], "it cannot be given back yet")
        bench.fans.refusingFans = []
        bench.round()
        expectEqual(bench.manual, [true, false])
        expectEqual(bench.targets[0], 7500)
        bench.round(20)
        expectEqual(bench.manual, [true, false], "not taken again by itself")
        try bench.controller.apply(bench.controller.settings)
        bench.round()
        expectEqual(bench.targets, [7500, 7500])
        expectEqual(bench.warnings, [])
    }

    test("rule 5: a fan that cannot be read is given back too")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round(2)
        bench.fans.unreadableFans = [0]
        bench.round(3)
        expectEqual(bench.manual, [false, true])
        expectEqual(bench.warnings, [.writeFailed])
        expectEqual(bench.controller.status().fans[0].speed, nil)
    }

    test("rule 7: asleep the fans are with macOS, awake the settings come back")
    {
        let bench = Bench(TundraSettings(mode: .beyondLimit))
        bench.round(3)
        bench.controller.prepareForSleep()
        expectEqual(bench.manual, [false, false])
        expect(bench.controller.status().isPaused)
        bench.fans.forgetWrites()
        bench.round(5)
        try bench.controller.apply(TundraSettings(mode: .fullBlast))
        bench.round(5)
        expectEqual(bench.fans.writes, [])
        bench.controller.wake()
        bench.round()
        expectEqual(bench.targets, [5616, 5200])
        expectEqual(bench.manual, [true, true])
    }

    test("rule 8: another program changing the target back is noticed on the third time")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.otherApp = "Macs Fan Control"
        bench.round(3)
        expectEqual(bench.warnings, [])
        let meddle = { bench.fans.fans[0].target = 2500 }
        bench.round(2, meanwhile: meddle)
        expectEqual(bench.warnings, [])
        bench.round(1, meanwhile: meddle)
        expectEqual(bench.warnings, [.otherProgram])
        expect(bench.controller.status().warnings[0].text.contains("Macs Fan Control"))
        expectEqual(bench.targets[0], 5616, "and it is put right every time")
        bench.round(10)
        expectEqual(bench.warnings, [], "gone once it stops")
    }

    test("rule 8: slow meddling is not a fight, an unknown program gets no name, mode changes count")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round()
        for _ in 0..<6
        {
            bench.round(1) { bench.fans.fans[1].isManual = false }
            bench.round(5)
        }
        expectEqual(bench.warnings, [])
        bench.round(3) { bench.fans.fans[1].isManual = false }
        expectEqual(bench.warnings, [.otherProgram])
        expect(bench.controller.status().warnings[0].text.hasPrefix("Another program"))
    }

    test("rule 8: Tundra's own changes never look like somebody else's")
    {
        let bench = Bench()
        for speed in stride(from: 2000.0, to: 7000, by: 100)
        {
            try bench.controller.apply(customSettings(fixedPlan(speed), fixedPlan(speed)))
            bench.round()
            expectEqual(bench.warnings, [])
        }
    }

    test("Automatic: gives the fans back once, then leaves another fan app alone")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round(3)
        try bench.controller.apply(TundraSettings())
        bench.round(3)
        expect(!bench.fans.fans[0].isManual && !bench.fans.fans[1].isManual, "both back with macOS")

        bench.fans.forgetWrites()
        bench.fans.fans[0].isManual = true
        bench.fans.fans[0].target = 4000
        bench.round(20)
        expectEqual(bench.fans.writes, [])
        expect(bench.fans.fans[0].isManual, "the other app keeps the fan")
        expectEqual(bench.warnings, [])

        try bench.controller.apply(TundraSettings())
        bench.round(2)
        expect(!bench.fans.fans[0].isManual, "choosing Automatic again takes it back")

        try bench.controller.apply(TundraSettings(mode: .fullBlast))
        bench.round(3)
        expectEqual(bench.targets, [5616, 5200], "and other modes still work afterwards")
    }

    test("rule 9: nothing is written while the fans already do as asked")
    {
        for settings in [TundraSettings(), TundraSettings(mode: .fullBlast), TundraSettings(mode: .beyondLimit), customSettings()]
        {
            let bench = Bench(settings)
            bench.round(2)
            bench.fans.forgetWrites()
            bench.round(60)
            expectEqual(bench.fans.writes, [], "\(settings.mode)")
        }
    }

    test("a damaged file is mentioned until new settings arrive")
    {
        let bench = Bench()
        bench.controller.fileProblem = "damaged"
        bench.round()
        expectEqual(bench.warnings, [.settingsFile])
        try bench.controller.apply(TundraSettings())
        expectEqual(bench.warnings, [])
    }
}

@MainActor
func heatTests()
{
    let quiet = customSettings(fixedPlan(2000), fixedPlan(2000))

    test("rule 6: 95 degrees for 5 seconds raises both fans to Apple's limit, not sooner")
    {
        let bench = Bench(quiet, core: 95)
        bench.round(5)
        expectEqual(bench.targets, [2000, 2000])
        bench.round()
        expectEqual(bench.targets, [5616, 5200])
        expectEqual(bench.warnings, [.heatProtection])
        expect(bench.controller.status().warnings[0].text.contains("both fans are running at Apple's limit or faster"))
    }

    test("rule 6: 94.9 never counts, a dip does not hide the heat, 5 seconds under the mark start it again")
    {
        let bench = Bench(quiet, core: 94.9)
        bench.round(60)
        expectEqual(bench.targets, [2000, 2000])
        for _ in 0..<5
        {
            bench.core = 99
            bench.round(5)
            bench.core = 94
            bench.round(6)
        }
        expectEqual(bench.targets, [2000, 2000])

        bench.core = 99
        bench.round(3)
        bench.core = 94
        bench.round(5)
        expectEqual(bench.targets, [2000, 2000], "under the mark it never starts")
        bench.core = 99
        bench.round()
        expectEqual(bench.targets, [5616, 5200])
    }

    test("rule 6: it ends only after 30 seconds in a row under 85")
    {
        let bench = Bench(quiet, core: 97)
        bench.round(6)
        bench.core = 85
        bench.round(100)
        expectEqual(bench.targets, [5616, 5200], "85 is not under 85")
        bench.core = 84
        bench.round(29)
        bench.core = 86
        bench.round()
        bench.core = 84
        bench.round(30)
        expectEqual(bench.targets, [5616, 5200])
        bench.round()
        expectEqual(bench.targets, [2000, 2000])
        expectEqual(bench.warnings, [])
    }

    test("rule 6: only ever raises, faster fans are left alone")
    {
        let beyond = Bench(TundraSettings(mode: .beyondLimit, beyondSpeed: 7000), core: 99)
        beyond.round(20)
        expectEqual(beyond.targets, [7000, 7000])
        let mixed = Bench(customSettings(fixedPlan(6500), fixedPlan(2000)), core: 99)
        mixed.round(20)
        expectEqual(mixed.targets, [6500, 5200])
    }

    test("rule 6: not in Automatic, but it is ready the moment another mode is chosen")
    {
        let bench = Bench(core: 99)
        bench.round(20)
        expectEqual(bench.manual, [false, false])
        expectEqual(bench.warnings, [])
        try bench.controller.apply(quiet)
        bench.round()
        expectEqual(bench.targets, [5616, 5200])
        for _ in 0..<10
        {
            try bench.controller.apply(quiet)
            bench.round()
            expectEqual(bench.targets, [5616, 5200])
        }
    }

    test("rule 6: a curve eases down from Apple's limit afterwards")
    {
        let plan = FanPlan(curve: FanCurve(sensor: Sensor.battery.id, startTemperature: 60, fullTemperature: 80))
        let bench = Bench(customSettings(plan, plan), core: 99)
        bench.fans.fixedTemperatures[Sensor.battery.id] = 30
        bench.round(5)
        expectEqual(bench.targets, [1836, 1700])
        bench.round()
        expectEqual(bench.targets, [5616, 5200])
        bench.core = 50
        bench.round(31)
        expectEqual(bench.targets, [5566, 5150])
    }

    test("rule 6: a missing reading is not a cool one, and the single cores stand in for it")
    {
        let bench = Bench(quiet, core: 97)
        bench.round(6)
        bench.fans.brokenSensors = Set([Sensor.hottestCore.id] + Sensor.intelCores.map(\.id))
        bench.round(60)
        expectEqual(bench.targets, [5616, 5200])

        let spare = Bench(quiet, core: 60)
        spare.fans.brokenSensors = [Sensor.hottestCore.id]
        spare.fans.fixedTemperatures[Sensor.intelCores[5].id] = 98
        spare.round(6)
        expectEqual(spare.targets, [5616, 5200])
    }

    test("with no processor reading at all, slow fans go to macOS and fast ones stay")
    {
        let bench = Bench(customSettings(fixedPlan(2000), fixedPlan(6000)))
        bench.round(2)
        bench.fans.brokenSensors = Set([Sensor.hottestCore.id] + Sensor.intelCores.map(\.id))
        bench.round(2)
        expectEqual(bench.manual, [true, true])
        bench.round()
        expectEqual(bench.manual, [false, true])
        expectEqual(bench.warnings, [.noProcessorReading])
        bench.fans.brokenSensors = []
        bench.round()
        expectEqual(bench.targets, [2000, 6000])
        expectEqual(bench.warnings, [])
    }
}

@MainActor
func smcTests()
{
    test("smc: numbers are read the way the Mac stores them")
    {
        expectEqual(SMCNumber.decode(type: "sp78", bytes: [0x5A, 0x00]), 90)
        expectEqual(SMCNumber.decode(type: "sp78", bytes: [0x4B, 0x40]), 75.25)
        expectEqual(SMCNumber.decode(type: "sp78", bytes: [0xFF, 0xFB]), -0.01953125)
        expectEqual(SMCNumber.decode(type: "flt ", bytes: [0x00, 0x80, 0xAF, 0x45]), 5616)
        expectEqual(SMCNumber.decode(type: "flt ", bytes: [0x00, 0x00, 0xC0, 0x7F]), nil, "NaN")
        expectEqual(SMCNumber.decode(type: "flt ", bytes: [0x00, 0x00, 0x80, 0x7F]), nil, "infinity")
        expectEqual(SMCNumber.decode(type: "ui8 ", bytes: [1]), 1)
        expectEqual(SMCNumber.decode(type: "flt ", bytes: [1, 2]), nil, "wrong length")
        expectEqual(SMCNumber.decode(type: "hex_", bytes: [1]), nil)
        expectEqual(SMCNumber.floatBytes(7500), [0x00, 0x60, 0xEA, 0x45])
    }

    test("simulation: the fans take seconds to reach a new speed")
    {
        let bench = Bench(TundraSettings(mode: .beyondLimit))
        bench.round(2)
        expect(bench.fans.fans[0].speed < 5500, "\(bench.fans.fans[0].speed)")
        bench.round(15)
        expect(bench.fans.fans[0].speed > 7400, "\(bench.fans.fans[0].speed)")
    }
}

@MainActor
func optionTests()
{
    func problem(_ arguments: String...) -> Bool
    {
        (try? HelperOptions(arguments)) == nil
    }

    test("options: a simulation must name its own files, and simulation options need one")
    {
        expect(problem("--simulate"))
        expect(problem("--simulate", "--socket", "/tmp/a"))
        expect(problem("--state", "/tmp/a"))
        expect(problem("--simulate-heat"))
        expect(problem("--socket"))
        expect(problem("--socket", "--simulate"))
        expect(problem("--faster"))
        let options = try HelperOptions(["--simulate", "--socket", "/tmp/a b", "--settings", "/tmp/c", "--state", "/tmp/d"])
        expect(options.simulate && options.socketPath == "/tmp/a b" && options.settingsPath == "/tmp/c")
    }

    test("options: pretend Macs and the check")
    {
        for mac in PretendMac.allCases
        {
            expectEqual(try HelperOptions(["--check", "--simulate", "--simulate-mac", mac.rawValue]).simulatedMac, mac)
        }
        expect(problem("--check", "--simulate", "--simulate-mac", "m99"))
        expect(problem("--check", "--simulate-mac", "m4"))
        expect(problem("--check", "--give-back"))
        expect(problem("--simulate", "--give-back"))
    }

    test("options: the allowed user must be a real non-root number")
    {
        for bad in ["0", "-1", "", "root", "501x", "4294967295", "99999999999"]
        {
            expect(problem("--allow-uid", bad), bad)
        }
        expectEqual(try HelperOptions(["--allow-uid", "501"]).allowedUser, 501)
        expectEqual(try HelperOptions([]).socketPath, "/var/run/uk.stewart.tundra.sock")
    }
}
