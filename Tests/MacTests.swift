import Foundation

let controllable = PretendMac.allCases.filter { $0 != .noFan && $0 != .desktop && $0 != .stubbornM4 }

func plainSettings(_ mode: FanMode, fans: Int) -> TundraSettings
{
    TundraSettings(mode: mode, fans: Array(repeating: FanPlan(), count: fans))
}

func fixedSettings(_ speeds: Double...) -> TundraSettings
{
    TundraSettings(mode: .custom, fans: speeds.map(fixedPlan))
}

extension Bench
{
    var limits: [Double] { fans.fans.map(\.limits.maximum) }
    var isWithMacOS: Bool { !manual.contains(true) && fans.hold == 0 }

    func choose(_ mode: FanMode) throws
    {
        try controller.apply(plainSettings(mode, fans: fans.fans.count))
    }

    func roundsUntilTaken(_ most: Int = 10) -> Int?
    {
        for count in 1...most
        {
            round()
            if !manual.contains(false)
            {
                return count
            }
        }
        return nil
    }
}

@MainActor
func macTests()
{
    for mac in controllable
    {
        test("\(mac.rawValue): full blast, automatic, sleep and stopping all do what they say")
        {
            let bench = Bench(plainSettings(.automatic, fans: PretendSMC(mac).fans.count), mac: mac)
            bench.round(3)
            expect(bench.isWithMacOS)
            expectEqual(bench.fans.writes, [], "nothing to do yet")

            try bench.choose(.fullBlast)
            expect(bench.roundsUntilTaken() != nil)
            bench.round(2)
            expectEqual(bench.targets, bench.limits)
            expectEqual(bench.warnings, [])
            bench.fans.forgetWrites()
            bench.round(30)
            expectEqual(bench.fans.writes, [], "no writes once it is as asked")

            bench.controller.prepareForSleep()
            expect(bench.isWithMacOS, "asleep")
            bench.fans.sleep()
            bench.round(3)
            expect(bench.isWithMacOS, "still asleep")
            bench.controller.wake()
            expect(bench.roundsUntilTaken() != nil, "awake")
            bench.round(2)
            expectEqual(bench.targets, bench.limits)

            try bench.choose(.automatic)
            bench.round()
            expect(bench.isWithMacOS, "automatic")

            try bench.choose(.fullBlast)
            expect(bench.roundsUntilTaken() != nil)
            expect(bench.controller.stop())
            expect(bench.isWithMacOS, "stopped")
            bench.fans.forgetWrites()
            bench.round(20)
            expectEqual(bench.fans.writes, [])
        }

        test("\(mac.rawValue): no fan ever goes past what this Mac allows")
        {
            let count = PretendSMC(mac).fans.count
            for speed in [-1e308, 0, 1, 4000, 7501, 11_999, 65_535, 1e308]
            {
                let bench = Bench(TundraSettings(mode: .custom, fans: Array(repeating: fixedPlan(speed), count: count)), mac: mac)
                expect(bench.roundsUntilTaken() != nil)
                for (target, limits) in zip(bench.targets, bench.fans.fans.map(\.limits))
                {
                    let ceiling = mac == .intel ? 7500 : limits.maximum
                    expectEqual(target, min(max(speed, limits.minimum), ceiling), "\(speed)")
                }
            }
        }

        test("\(mac.rawValue): fans left manual by a helper that died are given back first")
        {
            let bench = Bench(plainSettings(.automatic, fans: PretendSMC(mac).fans.count), mac: mac)
            { smc in
                for index in smc.fans.indices
                {
                    smc.fans[index].isManual = true
                }
                if smc.types["Ftst"] != nil
                {
                    try! smc.write("Ftst", type: "ui8 ", bytes: [1])
                }
            }
            expect(bench.isWithMacOS)
        }
    }

    test("m5: the lower case switch is used, and Ftst is never touched")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m5)
        expect(bench.fans.types["F0Md"] == nil && bench.fans.types["F0md"] != nil)
        expectEqual(bench.roundsUntilTaken(), 1, "no waiting")
        expectEqual(bench.fans.writes, [.manual(true, fan: 0), .target(7826, fan: 0), .manual(true, fan: 1), .target(7826, fan: 1)])
    }

    test("m1: with an Ftst it does not need, Ftst is still never written")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m1)
        { $0.types["Ftst"] = SMCNumber.byte }
        expectEqual(bench.roundsUntilTaken(), 1)
        expect(bench.controller.stop())
        expect(!bench.fans.writes.contains(.hold(true)))
    }

    test("m5: a refusal without an Ftst counts as a failed write, not as waiting")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m5)
        bench.fans.refusingFans = [0, 1]
        bench.round(2)
        expectEqual(bench.warnings, [])
        bench.round()
        expectEqual(bench.warnings, [.writeFailed, .writeFailed])
        expect(bench.isWithMacOS)
    }

    test("old Intel: one bit a fan, and the other bits stay as they were")
    {
        let bench = Bench(fixedSettings(3000, 3100), mac: .oldIntel)
        { $0.otherBits = 0xA5F0 }
        bench.round()
        expectEqual(bench.targets, [3000, 3100])
        expectEqual(try bench.fans.read("FS! ").bytes, [0xA5, 0xF3])
        let mac = try bench.fans.asMac()
        try mac.letGo(0)
        expectEqual(try bench.fans.read("FS! ").bytes, [0xA5, 0xF2])
        expectEqual(bench.manual, [false, true])
        expect(bench.controller.stop())
        expectEqual(try bench.fans.read("FS! ").bytes, [0xA5, 0xF0])
    }

    test("mode 3 is macOS, not Tundra, and is not written over")
    {
        for mac in [PretendMac.m1, .m4, .m5]
        {
            let bench = Bench(plainSettings(.automatic, fans: 2), mac: mac)
            for index in bench.fans.fans.indices
            {
                bench.fans.fans[index].mode = 3
            }
            expectEqual(try bench.fans.asMac().readFan(0).isManual, false)
            expect(bench.controller.giveBack())
            bench.round(3)
            expectEqual(bench.fans.writes, [], mac.rawValue)
            expectEqual(bench.fans.fans.map(\.mode), [3, 3])
        }
    }

    test("a fan taken but not given a speed is let go in the same round")
    {
        for mac in [PretendMac.oldIntel, .intel, .m1, .m5]
        {
            let bench = Bench(fixedSettings(3000, 3000), mac: mac)
            bench.fans.refusingTargets = [1]
            for _ in 0..<6
            {
                bench.round()
                expectEqual(bench.manual, [true, false], mac.rawValue)
            }
            expectEqual(bench.warnings, [.writeFailed])
        }
    }

    test("a write that is accepted but does nothing is not called given back")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m5)
        bench.round(2)
        bench.fans.ignoringFans = [1]
        expect(!bench.controller.stop())
        expectEqual(bench.manual, [false, true])
    }

    test("a fan that could not be given back before sleep is tried again while waiting")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .intel)
        bench.round(2)
        bench.fans.refusingFans = [1]
        bench.controller.prepareForSleep()
        expectEqual(bench.manual, [false, true])
        bench.fans.refusingFans = []
        bench.round()
        expectEqual(bench.manual, [false, false])
        bench.fans.forgetWrites()
        bench.round(5)
        expectEqual(bench.fans.writes, [])
    }

    test("one fan: one setting, and words that fit one fan")
    {
        let bench = Bench(fixedSettings(3000), core: 101, mac: .oneFan)
        bench.round(6)
        expectEqual(bench.targets, [7199])
        expectEqual(bench.controller.status().warnings.map(\.text),
                    ["The processor is very hot, so the fan is running at Apple's limit until it cools."])
        expect((try? bench.controller.apply(fixedSettings(3000, 3000))) == nil, "two settings for one fan")
        expectEqual(FanNames.title(0, of: 1), "Fan")
        expectEqual((0..<2).map { FanNames.title($0, of: 2) }, ["Left fan", "Right fan"])
        expectEqual((0..<3).map { FanNames.title($0, of: 3) }, ["Fan 1", "Fan 2", "Fan 3"])
    }

    test("three fans: each one is run and named")
    {
        let bench = Bench(fixedSettings(2000, 3000, 4000), mac: .m1)
        { smc in
            smc.fans.append(smc.fans[0])
            for ending in ["Ac", "Tg", "Mn", "Mx", "Md"]
            {
                smc.types["F2\(ending)"] = smc.types["F0\(ending)"]
            }
        }
        bench.round()
        expectEqual(bench.targets, [2000, 3000, 4000])
        bench.fans.refusingFans = [2]
        try bench.controller.apply(fixedSettings(2000, 3000, 4500))
        bench.round(3)
        expect(bench.controller.status().warnings.first?.text.hasPrefix("Fan 3 stopped") == true)
        bench.fans.refusingFans = []
        expect(bench.controller.stop())
        expectEqual(bench.manual, [false, false, false])
    }

    test("Apple silicon: the heat protection starts at 100 and ends under 90")
    {
        let bench = Bench(fixedSettings(3000, 3000), core: 99.5, mac: .m5)
        bench.round(60)
        expectEqual(bench.targets, [3000, 3000])
        bench.core = 100
        bench.round(6)
        expectEqual(bench.targets, [7826, 7826])
        expectEqual(bench.warnings, [.heatProtection])
        bench.core = 90
        bench.round(60)
        expectEqual(bench.targets, [7826, 7826], "90 is not under 90")
        bench.core = 89
        bench.round(31)
        expectEqual(bench.targets, [3000, 3000])
    }

    test("going past Apple's limit is refused where nobody has measured it")
    {
        for mac in controllable where mac != .intel
        {
            let count = PretendSMC(mac).fans.count
            let bench = Bench(plainSettings(.beyondLimit, fans: count), mac: mac)
            expectEqual(bench.controller.settings.mode, .automatic, "saved settings become Automatic")
            do
            {
                try bench.choose(.beyondLimit)
                expect(false, "it was allowed on \(mac.rawValue)")
            }
            catch
            {
                expectEqual(error as? SettingsProblem, .beyondNotOffered)
            }
            expect(!bench.controller.status().modes.contains(.beyondLimit))
        }
        expect(Bench().controller.status().modes.contains(.beyondLimit))
        let mac = try PretendSMC(.m5).asMac()
        expect((try? mac.setTarget(7827, fan: 0)) == nil, "not even straight to the hardware")
        expect((try? mac.setTarget(2316, fan: 0)) == nil)
        try mac.setTarget(7826, fan: 0)
    }

    test("no fan: temperatures and nothing else")
    {
        let smc = PretendSMC(.noFan)
        let reader = LocalReader { try smc.asMac(isRoot: false) }
        let status = reader.readNow()
        expectEqual(status?.fans, [])
        expectEqual(status?.modes, [])
        expect(status?.temperature(.hottestCore) != nil && status?.temperature(.battery) != nil)
        expectEqual(smc.writes, [])
    }

    test("the app reads by itself only where the helper could do nothing")
    {
        for mac in PretendMac.allCases
        {
            let status = LocalReader { try PretendSMC(mac).asMac(isRoot: false) }.readNow()
            expectEqual(status != nil, mac == .noFan || mac == .desktop, mac.rawValue)
        }
        var isBusy = true
        let reader = LocalReader
        {
            if isBusy
            {
                throw HardwareError(text: "busy")
            }
            return try PretendSMC(.noFan).asMac(isRoot: false)
        }
        expect(reader.readNow() == nil)
        isBusy = false
        expect(reader.readNow() != nil, "one bad moment is not remembered")
    }
}

@MainActor
func holdTests()
{
    func waiting() -> Bench
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
        bench.round(2)
        return bench
    }

    func taken() -> Bench
    {
        let bench = waiting()
        bench.round(5)
        return bench
    }

    test("m4: it asks once, says it is waiting, and has both fans within a few seconds")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
        bench.round()
        expectEqual(bench.fans.writes, [.hold(true)], "the mode is tried first, then Ftst, and no speed")
        expectEqual(bench.warnings, [.waiting])
        expectEqual(bench.manual, [false, false])
        let rounds = bench.roundsUntilTaken() ?? 99
        expect(rounds >= 3 && rounds <= 5, "\(rounds) more rounds")
        expectEqual(bench.fans.writes.filter { $0 == .hold(true) }.count, 1)
        bench.round()
        expectEqual(bench.warnings, [])
        expectEqual(bench.targets, [7826, 7826])
    }

    test("m4: waiting never blocks the loop")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .stubbornM4)
        let started = Date()
        bench.round(10)
        expect(Date().timeIntervalSince(started) < 0.2)
    }

    test("m4 that never lets go: given up after 15 seconds, Ftst cleared, not tried again by itself")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .stubbornM4)
        bench.round(15)
        expectEqual(bench.warnings, [.waiting])
        expectEqual(bench.fans.hold, 1)
        bench.round()
        expectEqual(bench.warnings, [.writeFailed])
        expectEqual(bench.controller.status().warnings[0].text,
                    "macOS kept hold of the fans for 15 seconds, so Tundra stopped asking and macOS is running them.")
        expect(bench.isWithMacOS)
        bench.fans.forgetWrites()
        bench.round(60)
        expectEqual(bench.fans.writes, [])

        bench.fans.isLettingGo = true
        try bench.controller.apply(bench.controller.settings)
        expect(bench.roundsUntilTaken() != nil, "trying again works")
        bench.round()
        expectEqual(bench.warnings, [])
    }

    test("m4 that never lets go: changing settings does not stretch the 15 seconds")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .stubbornM4)
        for second in 0..<16
        {
            try bench.controller.apply(fixedSettings(3000 + Double(second), 3000))
            bench.round()
        }
        expectEqual(bench.warnings, [.writeFailed])
        expect(bench.isWithMacOS)
    }

    test("m4: an Ftst that cannot be written is a failed write, and macOS keeps the fans")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
        bench.fans.isRefusingHold = true
        bench.round(3)
        expect(bench.warnings.contains(.writeFailed) && !bench.warnings.contains(.waiting))
        bench.round(20)
        expect(bench.isWithMacOS)
        expectEqual(bench.fans.writes, [])
    }

    test("m4: every way out while still waiting puts Ftst back")
    {
        let automatic = waiting()
        expectEqual(automatic.fans.hold, 1)
        try automatic.choose(.automatic)
        automatic.round()
        expect(automatic.isWithMacOS, "automatic")
        expectEqual(automatic.warnings, [])

        let stopped = waiting()
        expect(stopped.controller.stop())
        expect(stopped.isWithMacOS, "stopped")

        let asleep = waiting()
        asleep.controller.prepareForSleep()
        expect(asleep.isWithMacOS, "asleep")
        expectEqual(asleep.warnings, [])

        let given = waiting()
        expect(given.controller.giveBack())
        expect(given.isWithMacOS, "given back")
    }

    test("m4: fans are let go before Ftst is, so macOS never meets a manual fan")
    {
        let bench = taken()
        bench.fans.forgetWrites()
        expect(bench.controller.stop())
        expectEqual(bench.fans.writes, [.manual(false, fan: 0), .manual(false, fan: 1), .hold(false)])
    }

    test("m4: a lost sensor on one fan gives both back")
    {
        let plan = FanPlan(curve: FanCurve(sensor: Sensor.battery.id, startTemperature: 25, fullTemperature: 45))
        let bench = Bench(TundraSettings(mode: .custom, fans: [plan, fixedPlan(3000)]), mac: .m4)
        expect(bench.roundsUntilTaken() != nil)
        bench.fans.brokenSensors = [Sensor.battery.id]
        bench.round(2)
        expectEqual(bench.manual, [true, true])
        bench.round()
        expect(bench.isWithMacOS)
        expectEqual(bench.warnings, [.sensorLost])
        expect(bench.controller.status().warnings[0].text.contains("both fans"))
    }

    test("m4: a speed that cannot be set gives both fans back, Ftst too")
    {
        let bench = Bench(fixedSettings(3000, 3000), mac: .m4)
        bench.fans.refusingTargets = [1]
        for _ in 0..<12
        {
            bench.round()
            expect(!bench.manual[1], "manual with no speed of ours")
        }
        expect(bench.isWithMacOS)
        expectEqual(bench.warnings, [.writeFailed])
    }

    test("m4: sleep forgets everything, and waking asks again from the start")
    {
        let bench = taken()
        bench.fans.sleep()
        bench.controller.prepareForSleep()
        bench.controller.wake()
        bench.fans.forgetWrites()
        bench.round()
        expectEqual(bench.warnings, [.waiting])
        expectEqual(bench.fans.writes, [.hold(true)])
        expect(bench.roundsUntilTaken() != nil)
    }

    test("m4: Ftst cleared by somebody else is asked for again")
    {
        let bench = taken()
        bench.fans.isTakingBack = true
        try bench.fans.write("Ftst", type: "ui8 ", bytes: [0])
        bench.round()
        expectEqual(bench.manual, [false, false])
        expect(bench.roundsUntilTaken() != nil)
        bench.round()
        expectEqual(bench.targets, [7826, 7826])
    }

    test("m4: it is not given back while Ftst is still 1, or cannot be read")
    {
        let stuck = taken()
        stuck.fans.isRefusingHold = true
        expect(!stuck.controller.stop())
        expectEqual(stuck.manual, [false, false])
        stuck.fans.isRefusingHold = false
        expect(stuck.controller.giveBack())

        let unknown = taken()
        unknown.fans.isHoldUnreadable = true
        expect(!unknown.controller.stop())
        expectEqual(unknown.fans.hold, 0, "it is cleared all the same")
        unknown.fans.isHoldUnreadable = false
        expect(unknown.controller.giveBack())
    }

    test("m4: an Ftst that will not clear in Automatic is reported and tried until it does")
    {
        let bench = taken()
        bench.fans.isRefusingHold = true
        try bench.choose(.automatic)
        bench.round(5)
        expectEqual(bench.warnings, [.writeFailed])
        bench.fans.isRefusingHold = false
        bench.round(2)
        expect(bench.isWithMacOS)
        expectEqual(bench.warnings, [])
    }

    test("m4: in Automatic another fan app may use Ftst and the fans in peace")
    {
        let bench = taken()
        try bench.choose(.automatic)
        bench.round(3)
        bench.fans.forgetWrites()
        try bench.fans.write("Ftst", type: "ui8 ", bytes: [1])
        bench.fans.fans[0].isManual = true
        bench.round(20)
        expectEqual(bench.fans.writes, [.hold(true)], "only the other app wrote")
    }
}
