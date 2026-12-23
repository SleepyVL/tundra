import Foundation

extension Bench
{
    func modeKey(_ fan: Int) -> String
    {
        fans.types["F\(fan)md"] == nil ? "F\(fan)Md" : "F\(fan)md"
    }

    func giveBackPatiently(for seconds: Double = 10) -> Bool
    {
        let deadline = now + seconds
        while now < deadline
        {
            controller.advance(to: now)
            if controller.giveBack()
            {
                return true
            }
            now += 0.2
        }
        return controller.giveBack(isLastTry: true)
    }
}

@MainActor
func giveBackTests()
{
    func running(_ mac: PretendMac = .m4) -> Bench
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: mac)
        bench.round(8)
        bench.fans.forgetWrites()
        return bench
    }

    func leftManual(_ mode: FanMode, _ mac: PretendMac = .m4, wait: [TimeInterval] = [4, 4]) -> Bench
    {
        Bench(plainSettings(mode, fans: 2), mac: mac)
        { smc in
            smc.advance(to: 1000)
            smc.secondsToLetGo = wait
            smc.fans[0].isManual = true
            smc.fans[1].isManual = true
        }
    }

    test("pretend m4: a manual fan stays manual when Ftst goes, and then refuses mode 0")
    {
        let smc = running().fans
        try smc.write("Ftst", type: "ui8 ", bytes: [0])
        smc.advance(to: 1100)
        expectEqual(smc.fans.map(\.isManual), [true, true])
        expect((try? smc.write("F0Md", type: "ui8 ", bytes: [0])) == nil)
    }

    test("giving back: one failed write never lets Ftst go before the fan")
    {
        for fan in 0..<2
        {
            let bench = running()
            bench.fans.failingWrites["F\(fan)Md"] = 1
            expect(bench.controller.stop())
            expect(bench.isWithMacOS)
            expectEqual(bench.fans.writes.last, .hold(false))
            expectEqual(bench.fans.writes.filter { $0 == .hold(false) }.count, 1)
        }
    }

    test("giving back: Ftst stays while a fan will not go, in Automatic, asleep and stopping")
    {
        let automatic = running()
        automatic.fans.failingWrites["F0Md"] = 12
        try automatic.choose(.automatic)
        automatic.round(2)
        expectEqual(automatic.manual, [true, false])
        expectEqual(automatic.fans.hold, 1)
        automatic.round(3)
        expect(automatic.isWithMacOS)
        expectEqual(automatic.warnings, [])

        let asleep = running()
        asleep.fans.failingWrites["F1Md"] = 7
        asleep.controller.prepareForSleep()
        expectEqual(asleep.fans.hold, 1)
        asleep.round(2)
        expect(asleep.isWithMacOS)

        let stopping = running()
        stopping.fans.failingWrites["F1Md"] = 7
        expect(!stopping.controller.stop())
        expectEqual(stopping.fans.hold, 1)
        expect(stopping.giveBackPatiently())
        expect(stopping.isWithMacOS)
    }

    test("giving back: a manual fan with Ftst 0 is asked for, over rounds, before any setting is used")
    {
        for wait in [[4, 4], [3, 7], [7, 3]] as [[TimeInterval]]
        {
            let bench = leftManual(.fullBlast, wait: wait)
            expectEqual(bench.fans.hold, 1, "asked at once")
            bench.round()
            expectEqual(bench.warnings, [.waiting])
            var rounds = 1
            while !bench.fans.writes.contains(.hold(false)) && rounds < 20
            {
                expect(!bench.fans.writes.contains { if case .target = $0 { return true } else { return false } })
                bench.round()
                rounds += 1
            }
            expect(rounds <= 9, "\(rounds) rounds")
            bench.round(12)
            expectEqual(bench.manual, [true, true])
            expectEqual(bench.targets, [7826, 7826])
            expectEqual(bench.warnings, [])

            let automatic = leftManual(.automatic, wait: wait)
            automatic.round(9)
            expect(automatic.isWithMacOS, "\(wait)")
            automatic.fans.forgetWrites()
            automatic.round(20)
            expectEqual(automatic.fans.writes, [])
        }
    }

    test("giving back: a manual fan with Ftst 0 is given back when stopping, within 10 seconds")
    {
        let bench = running()
        bench.fans.secondsToLetGo = [3, 7]
        try bench.fans.write("Ftst", type: "ui8 ", bytes: [0])
        expect(!bench.controller.stop())
        expect(bench.giveBackPatiently(for: bench.controller.givingBackTime))
        expect(bench.isWithMacOS)
    }

    test("giving back: when time runs out Ftst is cleared as the last act, and it is not called done")
    {
        let stopping = leftManual(.fullBlast, .stubbornM4)
        expectEqual(stopping.fans.hold, 1)
        expect(!stopping.controller.stop())
        expect(!stopping.giveBackPatiently())
        expectEqual(stopping.fans.hold, 0)
        expectEqual(stopping.fans.writes.last, .hold(false))

        let starting = leftManual(.automatic, .stubbornM4)
        starting.round(15)
        expectEqual(starting.fans.hold, 1)
        starting.round()
        expectEqual(starting.fans.hold, 0)
        starting.round(5)
        expectEqual(starting.warnings, [.writeFailed])
        var held = 0
        starting.round(300) { held += Int(starting.fans.hold) }
        expect(held < 100, "it asks now and then, not for ever: \(held)")
        starting.fans.isLettingGo = true
        starting.round(90)
        expect(starting.isWithMacOS)
        expectEqual(starting.warnings, [])
    }

    test("giving back: the time allowed is 10 seconds with Ftst and 3 without")
    {
        expectEqual(running(.m4).controller.givingBackTime, 10)
        expectEqual(running(.m5).controller.givingBackTime, 3)
    }

    test("giving back: a fan just taken goes back whatever it reads, and so does Ftst")
    {
        for mac in [PretendMac.oldIntel, .intel, .m1, .m5]
        {
            let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: mac)
            bench.fans.isReadingLate = true
            bench.round()
            expect(bench.manual.contains(true), mac.rawValue)
            if bench.controller.stop()
            {
                expect(bench.isWithMacOS, "\(mac.rawValue) was called done too soon")
            }
            expect(bench.giveBackPatiently())
            expect(bench.isWithMacOS, mac.rawValue)
        }
        let waiting = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
        waiting.fans.isReadingLate = true
        waiting.round()
        expectEqual(waiting.fans.hold, 1)
        waiting.controller.stop()
        expectEqual(waiting.fans.hold, 0)
    }

    test("reading back a second late changes nothing on any Mac")
    {
        for mac in controllable
        {
            let bench = Bench(plainSettings(.fullBlast, fans: PretendSMC(mac).fans.count), mac: mac)
            bench.fans.isReadingLate = true
            bench.round(12)
            expectEqual(bench.targets, bench.limits, mac.rawValue)
            expectEqual(bench.warnings, [], mac.rawValue)
            bench.round(60)
            expectEqual(bench.warnings, [], mac.rawValue)
            try bench.choose(.automatic)
            bench.round(4)
            expect(bench.isWithMacOS, mac.rawValue)
            expectEqual(bench.warnings, [], mac.rawValue)
        }
    }

    test("m4: an unreadable Ftst counts as 1, so 0 is written in Automatic too")
    {
        let bench = running()
        bench.fans.isHoldUnreadable = true
        try bench.choose(.automatic)
        bench.round(5)
        expect(bench.isWithMacOS)
        expectEqual(bench.warnings, [.writeFailed], "not called done, it cannot be seen")
        expectEqual(bench.fans.writes.filter { $0 == .hold(false) }.count, 5, "once a round")
        bench.fans.isHoldUnreadable = false
        bench.round(2)
        expectEqual(bench.warnings, [])
    }

    test("m4: a mode write that is accepted but does nothing ends in macOS having both fans")
    {
        for start in [0, 8]
        {
            let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
            bench.round(start)
            bench.fans.deafKeys = ["F1Md"]
            bench.fans.fans[1].mode = 3
            bench.round(25)
            expect(bench.isWithMacOS, "\(start)")
            expect(bench.warnings.contains(.writeFailed) && !bench.warnings.contains(.otherProgram))
            bench.fans.forgetWrites()
            bench.round(60)
            expectEqual(bench.fans.writes, [])
        }
    }

    test("m4: a mode write that is accepted but not used asks for Ftst like a refusal")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m4)
        bench.fans.isGuarded = false
        bench.fans.deafKeys = ["F0Md", "F1Md"]
        bench.round()
        expectEqual(bench.fans.hold, 1)
        expectEqual(bench.warnings, [.waiting])
    }

    test("a speed that is accepted 15 times and never read back sends that fan home, blaming nobody")
    {
        for mac in [PretendMac.oldIntel, .intel, .m1, .m5]
        {
            let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: mac)
            bench.fans.deafKeys = ["F0Tg"]
            bench.round(15)
            expectEqual(bench.manual, [true, true], mac.rawValue)
            expectEqual(bench.warnings, [], mac.rawValue)
            bench.round()
            expectEqual(bench.manual, [false, true], mac.rawValue)
            expectEqual(bench.warnings, [.writeFailed], mac.rawValue)
        }
    }

    test("one round that reads back as asked starts the 15 again")
    {
        let bench = Bench(plainSettings(.fullBlast, fans: 2), mac: .m5)
        bench.round(2)
        for _ in 0..<4
        {
            bench.round(14) { bench.fans.fans[0].target = 2500 }
            bench.round()
        }
        expect(!bench.warnings.contains(.writeFailed))
        expectEqual(bench.manual, [true, true])
        bench.round(16) { bench.fans.fans[0].target = 2500 }
        expect(bench.warnings.contains(.writeFailed))
        expectEqual(bench.manual, [false, true])
    }

    test("choosing new settings does not start the 15 again")
    {
        let bench = Bench(fixedSettings(3000, 3000), mac: .m5)
        bench.fans.deafKeys = ["F0Tg"]
        for step in 0..<16
        {
            try bench.controller.apply(fixedSettings(3000 + Double(step) * 10, 3000))
            bench.round()
        }
        expectEqual(bench.manual, [false, true])
    }

    test("an unknown program is only guessed at, a known one is named")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast))
        bench.round(3)
        bench.round(3) { bench.fans.fans[0].target = 2500 }
        expect(bench.controller.status().warnings.first?.text.contains("may be") == true)
        bench.otherApp = "Macs Fan Control"
        bench.round(1) { bench.fans.fans[0].target = 2500 }
        expect(bench.controller.status().warnings.first?.text.hasPrefix("Macs Fan Control is") == true)
    }

    test("a known fan app that never stops wins: Tundra steps aside, says so, and a new choice starts again")
    {
        for mac in [PretendMac.intel, .m4, .m5]
        {
            let bench = Bench(TundraSettings(mode: .fullBlast), mac: mac)
            bench.otherApp = "Macs Fan Control"
            bench.round(12)
            let top = bench.targets
            let meddle =
            {
                for index in bench.fans.fans.indices
                {
                    bench.fans.fans[index].isManual = true
                    bench.fans.fans[index].target = 2500
                }
            }
            bench.round(20, meanwhile: meddle)
            bench.fans.forgetWrites()
            bench.round(20, meanwhile: meddle)
            expectEqual(bench.fans.writes.count, 0, "\(mac) is left to the other app")
            let warnings = bench.controller.status().warnings
            expect(!warnings.isEmpty && warnings.allSatisfy { $0.kind == .otherProgram && $0.text.contains("Quit Macs Fan Control") }, "\(mac)")
            try bench.controller.apply(TundraSettings(mode: .fullBlast))
            bench.round(12)
            expectEqual(bench.targets, top, "\(mac) runs again")
            expectEqual(bench.warnings, [], "\(mac)")
        }
    }

    test("starting up: the fans go back before limits, battery or sensors are looked at")
    {
        func manual(_ mac: PretendMac, _ prepare: (PretendSMC) -> Void) -> PretendSMC
        {
            let smc = PretendSMC(mac)
            for index in smc.fans.indices
            {
                smc.fans[index].isManual = true
            }
            prepare(smc)
            return smc
        }
        for key in ["F1Mn", "F1Mx", "F1Tg"]
        {
            let smc = manual(.intel) { $0.passingErrors[key] = 1000 }
            expect((try? smc.asMac(givesBackFirst: true)) == nil, key)
            expectEqual(smc.fans.map(\.isManual), [false, false], key)
        }
        let uncounted = manual(.intel) { $0.passingErrors["FNum"] = 1000 }
        expect((try? uncounted.asMac(givesBackFirst: true)) == nil)
        expectEqual(uncounted.fans.map(\.isManual), [false, false], "even when they cannot be counted")

        let halfKnown = manual(.intel) { $0.passingErrors["F1Md"] = 1000 }
        expect((try? halfKnown.asMac(givesBackFirst: true)) == nil)
        expectEqual(halfKnown.fans.map(\.isManual), [false, true], "the known one goes back")

        let listless = manual(.m5) { $0.missingListPlaces = [3] }
        expectEqual(try listless.asMac(givesBackFirst: true).sensorProblem == nil, false)
        expectEqual(listless.fans.map(\.isManual), [false, false])

        let looking = manual(.intel) { _ in }
        _ = try looking.asMac(givesBackFirst: false)
        _ = try looking.asMac(isRoot: false, givesBackFirst: true)
        expectEqual(looking.writes, [], "a check, or no root, changes nothing")
    }

    test("--give-back: needs no battery, limits or sensors, and waits for an M4 like the helper does")
    {
        for mac in [PretendMac.intel, .m5]
        {
            let smc = PretendSMC(mac)
            smc.fans[0].isManual = true
            smc.fans[0].limits = FanLimits(minimum: .nan, maximum: 0)
            smc.passingErrors["F1Mx"] = 1000
            smc.missingListPlaces = [0]
            expect(HelperService.giveBack(FanSwitches(smc: smc, isRoot: true)))
            expectEqual(smc.fans.map(\.isManual), [false, false])
        }
        let desktop = PretendSMC(.desktop)
        desktop.advance(to: HelperService.now)
        desktop.fans[0].isManual = true
        expect(HelperService.giveBack(FanSwitches(smc: desktop, isRoot: true)))
        expect(!desktop.fans[0].isManual && desktop.hold == 0)
        let notRoot = PretendSMC(.m5)
        notRoot.fans[0].isManual = true
        expect(!HelperService.giveBack(FanSwitches(smc: notRoot, isRoot: false)))
        expectEqual(notRoot.writes, [])
    }

    test("a sleep that was called off changes nothing at all")
    {
        for mac in controllable
        {
            let count = PretendSMC(mac).fans.count
            let bench = Bench(TundraSettings(mode: .custom, fans: Array(repeating: fixedPlan(2400), count: count)), core: 101, mac: mac)
            bench.round(14)
            expectEqual(bench.warnings, [.heatProtection], mac.rawValue)
            bench.fans.forgetWrites()
            for _ in 0..<20
            {
                bench.controller.wake()
                bench.round(5)
                expectEqual(bench.targets, bench.limits, mac.rawValue)
            }
            expectEqual(bench.fans.writes, [], mac.rawValue)
        }
        let stubborn = Bench(plainSettings(.fullBlast, fans: 2), mac: .stubbornM4)
        for _ in 0..<4
        {
            stubborn.round(5)
            stubborn.controller.wake()
        }
        expectEqual(stubborn.warnings, [.writeFailed], "nor does it stretch the 15 seconds")
    }

    test("limits: believable from 2,000 to 12,000, and read again before being doubted")
    {
        for (maximum, isFine) in [(1999.0, false), (2000, true), (12_000, true), (12_001, false)]
        {
            let smc = PretendSMC(.m1)
            smc.fans[0].limits = FanLimits(minimum: 1000, maximum: maximum)
            expectEqual(try smc.asMac().readOnlyReason == nil, isFine, "\(maximum)")
        }
        let smc = PretendSMC(.m1)
        smc.misreadings = ["F0Mx": [0, 10], "F1Mn": [0]]
        expectEqual(try smc.asMac().readOnlyReason, nil)
    }

    test("limits: a lower maximum counts only once it has read the same 3 times")
    {
        let bench = Bench(TundraSettings(mode: .fullBlast), mac: .m1)
        bench.round(3)
        let lower = FanLimits(minimum: 1200, maximum: 3000)
        for limits in [lower, lower, FanLimits(minimum: 1200, maximum: 5779), lower, FanLimits(minimum: 1200, maximum: 3100), lower, lower]
        {
            bench.fans.fans[0].limits = limits
            bench.round()
            expectEqual(bench.targets, [5779, 5779])
            expectEqual(bench.controller.status().fans[0].limits?.maximum, 5779)
        }
        bench.round()
        expectEqual(bench.targets, [3000, 5779])
        expectEqual(bench.warnings, [])
    }

    test("hottest core: the highest of TCMX and the cores")
    {
        let bench = Bench(fixedSettings(2000, 2000), core: 30)
        bench.fans.fixedTemperatures[Sensor.intelCores[3].id] = 99
        bench.round(6)
        expectEqual(bench.controller.status().temperature(.hottestCore), 99)
        expectEqual(bench.targets, [5616, 5200])
    }

    test("hottest core: unreadable once more than half of the cores that worked give errors")
    {
        let bench = Bench(fixedSettings(2400, 2400), core: 60, mac: .m5)
        bench.round(2)
        let cores = bench.fans.types.keys.filter { $0.hasPrefix("Tp") || $0.hasPrefix("Tf") }.sorted()
        expectEqual(cores.count, 31)
        bench.fans.brokenSensors = Set(cores.prefix(15))
        bench.round()
        expect(bench.controller.status().temperature(.hottestCore) != nil)
        bench.fans.brokenSensors = Set(cores.prefix(16))
        bench.round()
        expect(bench.controller.status().temperature(.hottestCore) == nil)
        bench.round(2)
        expectEqual(bench.warnings, [.noProcessorReading])
        expect(bench.isWithMacOS)

        let blind = Bench(fixedSettings(2400, 2400), core: 60, mac: .m5)
        blind.fans.brokenSensors = Set(cores.prefix(16))
        blind.round(4)
        expectEqual(blind.warnings, [.noProcessorReading], "cores that never worked count too")
        expect(blind.isWithMacOS)

        let dozing = Bench(fixedSettings(2400, 2400), core: 60, mac: .m5)
        dozing.round()
        for core in cores.dropLast()
        {
            dozing.fans.fixedTemperatures[core] = 0
        }
        dozing.round(5)
        expectEqual(dozing.warnings, [], "0 is asleep, not an error")
    }

    test("key list: one place that keeps failing spoils it, a passing failure does not")
    {
        let smc = PretendSMC(.m5)
        var failures = 2
        let list = try smc.wholeList(4)
        { place in
            if place == 2 && failures > 0
            {
                failures -= 1
                throw HardwareError(text: "busy")
            }
            return "K\(place)"
        }
        expectEqual(list, ["K0", "K1", "K2", "K3"])
        smc.missingListPlaces = [40]
        expect((try? smc.keys()) == nil)
        expectEqual(try smc.asMac().sensorProblem == nil, false)
    }

    test("the check: a reason that root cannot change comes before the missing root")
    {
        func check(_ mac: PretendMac, isRoot: Bool, _ prepare: (PretendSMC) -> Void = { _ in }) throws -> Check
        {
            let smc = PretendSMC(mac)
            prepare(smc)
            return Check(try smc.asMac(isRoot: isRoot))
        }
        for isRoot in [true, false]
        {
            let none = try check(.noFan, isRoot: isRoot)
            expect(!none.isFine && none.text.contains("has no fan"))
            let desktop = try check(.desktop, isRoot: isRoot)
            expect(!desktop.isFine && desktop.text.contains("battery"))
            let unlisted = try check(.m5, isRoot: isRoot) { $0.missingListPlaces = [1] }
            expect(!unlisted.isFine && unlisted.text.contains("key number 1"))
        }
        let maybe = try check(.m5, isRoot: false)
        expect(!maybe.isFine && maybe.text.contains("look controllable") && maybe.text.contains("sudo"))
        expectEqual(try check(.m5, isRoot: true).isFine, true)
    }
}
