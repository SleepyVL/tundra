import Foundation

func customSettings(_ left: FanPlan = FanPlan(), _ right: FanPlan = FanPlan()) -> TundraSettings
{
    TundraSettings(mode: .custom, fans: [left, right])
}

extension MacAbilities
{
    static let measured = MacAbilities(fanCount: 2, beyondCeiling: 7500, heat: .intel, movesTogether: false, sensors: Sensor.intel)
}

extension TundraSettings
{
    func checked() throws -> TundraSettings
    {
        try checked(for: .measured)
    }
}

extension FanCurve
{
    func checked() throws -> FanCurve
    {
        try checked(for: .measured)
    }
}

func fixedPlan(_ speed: Double) -> FanPlan
{
    FanPlan(kind: .fixed, fixedSpeed: speed)
}

func temporaryFolder() -> String
{
    let path = "/tmp/tundra-\(UUID().uuidString.prefix(8))"
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

@MainActor
func expectProblem(_ expected: SettingsProblem?, _ settings: TundraSettings, line: Int = #line)
{
    do
    {
        _ = try settings.checked()
        expect(expected == nil, "should have been refused", line: line)
    }
    catch
    {
        expectEqual(error as? SettingsProblem, expected, line: line)
    }
}

@MainActor
func settingsTests()
{
    test("settings: NaN and infinity are refused wherever they turn up")
    {
        for bad in [Double.nan, .infinity, -.infinity, .signalingNaN]
        {
            expectProblem(.notANumber("speed past Apple's limit"), TundraSettings(beyondSpeed: bad))
            expectProblem(.notANumber("fixed speed"), customSettings(fixedPlan(3000), fixedPlan(bad)))
            expectProblem(.notANumber("start temperature"), customSettings(FanPlan(curve: FanCurve(startTemperature: bad))))
            expectProblem(.notANumber("full temperature"), customSettings(FanPlan(curve: FanCurve(fullTemperature: bad))))
        }
    }

    test("settings: negative and huge numbers are pulled into range")
    {
        let low = try TundraSettings(beyondSpeed: -1e300, fans: [fixedPlan(-5), fixedPlan(-.greatestFiniteMagnitude)]).checked()
        expectEqual(low.beyondSpeed, 0)
        expectEqual(low.fans.map(\.fixedSpeed), [0, 0])
        let high = try TundraSettings(beyondSpeed: 1e300, fans: [fixedPlan(7501), fixedPlan(.greatestFiniteMagnitude)]).checked()
        expectEqual(high.beyondSpeed, 7500)
        expectEqual(high.fans.map(\.fixedSpeed), [7500, 7500])
    }

    test("settings: a curve always runs uphill inside sensible temperatures")
    {
        let backwards = try FanCurve(startTemperature: 80, fullTemperature: 40).checked()
        expectEqual(backwards.startTemperature, 80)
        expectEqual(backwards.fullTemperature, 85)
        let huge = try FanCurve(startTemperature: 1e9, fullTemperature: 1e9).checked()
        expectEqual(huge.startTemperature, 100)
        expectEqual(huge.fullTemperature, 105)
        let tiny = try FanCurve(startTemperature: -1e9, fullTemperature: -1e9).checked()
        expectEqual(tiny.startTemperature, 20)
        expectEqual(tiny.fullTemperature, 25)
    }

    test("settings: unknown sensors, raw SMC keys and the wrong number of fans are refused")
    {
        expectProblem(.unknownSensor("nonsense"), customSettings(FanPlan(curve: FanCurve(sensor: "nonsense"))))
        expectProblem(.unknownSensor("TCMX"), customSettings(FanPlan(curve: FanCurve(sensor: "TCMX"))))
        for count in [0, 1, 3, 500]
        {
            expectProblem(.wrongFanCount(count), TundraSettings(fans: Array(repeating: FanPlan(), count: count)))
        }
        expectProblem(nil, TundraSettings())
    }

    test("sensors: every id and key appears once, and every key is four letters")
    {
        expectEqual(Set(Sensor.intel.map(\.id)).count, Sensor.intel.count)
        expectEqual(Set(Sensor.intel.map(\.key)).count, Sensor.intel.count)
        expect(Sensor.intel.allSatisfy { $0.key?.utf8.count == 4 })
    }

    test("settings file: saved and loaded again unchanged, readable by all and writable by the owner")
    {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let file = SettingsFile(path: "\(folder)/a folder/settings.json")
        expectEqual(file.load(for: .measured), .missing)
        let settings = customSettings(fixedPlan(4321))
        try file.save(settings)
        expectEqual(file.load(for: .measured), .found(settings))
        try file.save(TundraSettings(mode: .fullBlast))
        expectEqual(file.load(for: .measured), .found(TundraSettings(mode: .fullBlast)))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        expectEqual(mode, 0o644)
    }

    test("settings file: anything damaged is noticed and never loaded")
    {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let file = SettingsFile(path: "\(folder)/settings.json")
        try file.save(customSettings())
        let good = String(decoding: FileManager.default.contents(atPath: file.path) ?? Data(), as: UTF8.self)
        let damaged = ["", "{", "null", "[]", String(good.prefix(good.count / 2)),
                       good.replacingOccurrences(of: "\"custom\"", with: "\"turbo\""),
                       good.replacingOccurrences(of: "7500", with: "\"fast\""),
                       good.replacingOccurrences(of: "7500", with: "1e999"),
                       good.replacingOccurrences(of: "processor-hottest-core", with: "TCMX"),
                       good.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2"),
                       good + String(repeating: " ", count: 70_000)]
        for text in damaged
        {
            try Data(text.utf8).write(to: URL(fileURLWithPath: file.path))
            expectEqual(file.load(for: .measured), .damaged, String(text.prefix(60)))
        }
        try Data([0xFF, 0xFE, 0x00, 0x80]).write(to: URL(fileURLWithPath: file.path))
        expectEqual(file.load(for: .measured), .damaged)
        expectEqual(SettingsFile(path: folder).load(for: .measured), .damaged, "a folder is not a file")
    }
}

@MainActor
func messageTests()
{
    func problem(_ text: String) -> MessageProblem?
    {
        do
        {
            _ = try Message.decodeRequest(Data(text.utf8))
            return nil
        }
        catch
        {
            return error as? MessageProblem
        }
    }

    test("messages: both requests survive the trip")
    {
        for request in [Request(request: .status), Request(request: .set, settings: customSettings(fixedPlan(3000)))]
        {
            let line = try Message.line(request)
            expectEqual(line.last, UInt8(ascii: "\n"))
            expectEqual(line.filter { $0 == UInt8(ascii: "\n") }.count, 1)
            expectEqual(try Message.decodeRequest(line.dropLast()), request)
        }
    }

    test("messages: bad ones get a reason")
    {
        for text in ["", " ", "hello", "{}", "[]", "null", "{\"version\":1}", "{\"version\":1,\"request\":\"write\",\"key\":\"F0Tg\"}",
                     "{\"version\":1.5,\"request\":\"status\"}", String(repeating: "[", count: 16_000)]
        {
            expectEqual(problem(text), .unreadable, String(text.prefix(40)))
        }
        expectEqual(problem("{\"version\":2,\"request\":\"dance\"}"), .wrongVersion(2))
        expectEqual(problem("{\"version\":1,\"request\":\"set\"}"), .missingSettings)
        expectEqual(problem("{\"version\":1,\"request\":\"status\"}"), nil)
    }

    test("messages: lines arrive in pieces, in bunches, and never too long")
    {
        var buffer = LineBuffer()
        expectEqual(try buffer.add(Data("ab".utf8)), [])
        expectEqual(try buffer.add(Data("c\nde\n\nf".utf8)), [Data("abc".utf8), Data("de".utf8), Data()])
        expectEqual(try buffer.add(Data("\n".utf8)), [Data("f".utf8)])

        let longest = Data(repeating: 65, count: Wire.longestLine)
        expectEqual(try buffer.add(longest), [])
        expectEqual(try buffer.add(Data("\n".utf8)), [longest])
        expect((try? buffer.add(longest + Data("A".utf8))) == nil, "one byte too many")
        var another = LineBuffer()
        expect((try? another.add(longest + Data("A\n".utf8))) == nil, "too long even with its newline")
    }

    test("messages: the fullest possible status still fits on one line")
    {
        let fans = PretendSMC()
        for sensor in Sensor.intel
        {
            fans.fixedTemperatures[sensor.id] = 123.4
        }
        let controller = FanController(hardware: try fans.asMac(), otherFanApp: { OtherFanApps.macsFanControl })
        controller.fileProblem = String(repeating: "x", count: 200)
        controller.round(now: 0)
        let line = try Message.line(Reply(ok: true, status: controller.status()))
        expect(line.count < Wire.longestLine / 2, "\(line.count) bytes")
    }
}
