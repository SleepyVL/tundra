import Darwin
import Foundation

final class RunningHelper
{
    let folder = temporaryFolder()
    let process = Process()

    var socketPath: String { "\(folder)/socket" }
    var settingsPath: String { "\(folder)/settings.json" }
    var statePath: String { "\(folder)/state.json" }
    var client: HelperClient { HelperClient(path: socketPath) }

    init(_ helper: String, _ extra: [String] = [], prepare: (RunningHelper) -> Void = { _ in })
    {
        process.executableURL = URL(fileURLWithPath: helper)
        process.standardError = FileHandle.nullDevice
        prepare(self)
        process.arguments = ["--simulate", "--socket", socketPath, "--settings", settingsPath, "--state", statePath] + extra
        try? process.run()
        _ = waitUntil { self.isAnswering }
    }

    deinit
    {
        if process.isRunning
        {
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
        try? FileManager.default.removeItem(atPath: folder)
    }

    var isAnswering: Bool { status != nil }
    var status: HelperStatus? { try? client.exchange(Request(request: .status)).get() }
    var state: SimulatedState? { StateFile.read(statePath) }

    func set(_ settings: TundraSettings) -> Result<HelperStatus, HelperProblem>
    {
        client.exchange(Request(request: .set, settings: settings))
    }

    func end(with number: Int32) -> Int32?
    {
        kill(process.processIdentifier, number)
        return waitUntil { !self.process.isRunning } ? process.terminationStatus : nil
    }
}

final class RawConnection
{
    let descriptor: Int32

    init(_ path: String)
    {
        descriptor = (try? UnixSocket.open()) ?? -1
        _ = try? UnixSocket.withAddress(path) { connect(descriptor, $0, $1) }
    }

    deinit
    {
        close(descriptor)
    }

    func send(_ data: Data)
    {
        var left = data
        while !left.isEmpty
        {
            var watched = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            guard poll(&watched, 1, 1000) > 0 else
            {
                return
            }
            let sent = left.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            guard sent > 0 else
            {
                return
            }
            left = Data(left.dropFirst(sent))
        }
    }

    func send(_ text: String)
    {
        send(Data(text.utf8))
    }

    func replies(_ count: Int, within seconds: TimeInterval = 3) -> [Reply]
    {
        let deadline = Date(timeIntervalSinceNow: seconds)
        var received = Data()
        var bytes = [UInt8](repeating: 0, count: 65536)
        while received.filter({ $0 == UInt8(ascii: "\n") }).count < count, Date() < deadline
        {
            var watched = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&watched, 1, 100) > 0 else
            {
                continue
            }
            let size = read(descriptor, &bytes, bytes.count)
            guard size > 0 else
            {
                break
            }
            received.append(contentsOf: bytes[0..<size])
        }
        return received.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(Reply.self, from: $0) }
    }

    var wasHungUp: Bool
    {
        var watched = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        var byte: UInt8 = 0
        return poll(&watched, 1, 3000) > 0 && read(descriptor, &byte, 1) <= 0
    }
}

func waitUntil(_ seconds: TimeInterval = 5, _ condition: () -> Bool) -> Bool
{
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline
    {
        if condition()
        {
            return true
        }
        usleep(20_000)
    }
    return condition()
}

@MainActor
func helperTests(helper: String)
{
    let statusLine = "{\"version\":1,\"request\":\"status\"}\n"

    test("helper: says its own version, not the app's, and the app does not ask to update it")
    {
        let asked = Process()
        let output = Pipe()
        asked.executableURL = URL(fileURLWithPath: helper)
        asked.arguments = ["--version"]
        asked.standardOutput = output
        try asked.run()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        asked.waitUntilExit()
        expectEqual(printed, "\(Tundra.helperVersion)\n")
        let status = RunningHelper(helper).status
        expectEqual(status?.helperVersion, Tundra.helperVersion)
        expectEqual(status?.isFromOldHelper, false)
    }

    test("helper: modes sent over the socket reach the fans and are saved")
    {
        let running = RunningHelper(helper)
        expectEqual(running.status?.settings.mode, .automatic)
        expectEqual(running.status?.isSimulated, true)
        expectEqual(running.state?.fans.map(\.isManual), [false, false])
        for (mode, targets) in [(FanMode.fullBlast, [5616.0, 5200]), (.beyondLimit, [7500, 7500])]
        {
            let settings = TundraSettings(mode: mode)
            expectEqual(try? running.set(settings).get().settings, settings)
            expectEqual(running.state?.fans.map(\.target), targets)
            expectEqual(SettingsFile(path: running.settingsPath).load(for: .measured), .found(settings))
        }
    }

    for (name, number) in [("SIGTERM", SIGTERM), ("SIGINT", SIGINT), ("SIGHUP", SIGHUP)]
    {
        test("helper: \(name) gives the fans back, clears the socket away and leaves cleanly")
        {
            let running = RunningHelper(helper)
            _ = running.set(TundraSettings(mode: .beyondLimit))
            expectEqual(running.state?.fans.map(\.isManual), [true, true])
            expectEqual(running.end(with: number), 0)
            expectEqual(running.state?.fans.map(\.isManual), [false, false])
            expect(!FileManager.default.fileExists(atPath: running.socketPath))
        }
    }

    test("helper: SIGTERM in the middle of a storm of requests still ends with macOS in charge")
    {
        let running = RunningHelper(helper)
        let path = running.socketPath
        let storm = DispatchGroup()
        for _ in 0..<4
        {
            DispatchQueue.global().async(group: storm)
            {
                let client = HelperClient(path: path)
                while case .success = client.exchange(Request(request: .set, settings: TundraSettings(mode: .beyondLimit)))
                {
                }
            }
        }
        expect(waitUntil { running.state?.fans[0].isManual == true })
        usleep(300_000)
        expectEqual(running.end(with: SIGTERM), 0)
        storm.wait()
        expectEqual(running.state?.fans.map(\.isManual), [false, false])
    }

    test("helper: saved settings come back after a restart, even after being killed outright")
    {
        let running = RunningHelper(helper)
        _ = running.set(TundraSettings(mode: .fullBlast))
        _ = running.end(with: SIGKILL)
        expect(FileManager.default.fileExists(atPath: running.socketPath), "a killed helper leaves its socket")
        let again = RunningHelper(helper)
        { new in
            try? FileManager.default.removeItem(atPath: new.folder)
            try? FileManager.default.copyItem(atPath: running.folder, toPath: new.folder)
        }
        expectEqual(again.status?.settings.mode, .fullBlast)
        expect(waitUntil { again.state?.fans.map(\.target) == [5616, 5200] })
    }

    test("helper: a damaged settings file means Automatic, and it says so")
    {
        let running = RunningHelper(helper)
        { new in
            try? Data("{\"version\":1,\"settings\":{\"mode\":\"beyond".utf8).write(to: URL(fileURLWithPath: new.settingsPath))
        }
        expectEqual(running.status?.settings, TundraSettings())
        expectEqual(running.status?.warnings.map(\.kind), [.settingsFile])
        expectEqual(running.state?.fans.map(\.isManual), [false, false])
    }

    test("helper: bad messages get an error and the same connection carries on")
    {
        let running = RunningHelper(helper)
        let raw = RawConnection(running.socketPath)
        raw.send("nonsense\n\n{\"version\":1,\"request\":\"write\",\"key\":\"F0Tg\",\"value\":9000}\n{\"version\":7,\"request\":\"status\"}\n")
        raw.send(Data([0xFF, 0x00, 0xC3, 0x28, 0x0A]))
        raw.send("{\"version\":1,\"request\":\"set\",\"settings\":{\"mode\":\"beyondLimit\",\"beyondSpeed\":1e999,\"fans\":[]}}\n")
        raw.send(statusLine)
        let replies = raw.replies(7)
        expectEqual(replies.map(\.ok), [false, false, false, false, false, false, true])
        expect(replies.dropLast().allSatisfy { $0.error?.isEmpty == false })
        expectEqual(replies.last?.status?.settings.mode, .automatic)
    }

    test("helper: a message in tiny pieces works, one that never ends its line is cut off")
    {
        let running = RunningHelper(helper)
        let slow = RawConnection(running.socketPath)
        for letter in statusLine
        {
            slow.send(String(letter))
            usleep(1000)
        }
        expectEqual(slow.replies(1).map(\.ok), [true])

        let endless = RawConnection(running.socketPath)
        endless.send(Data(repeating: 65, count: 20_000))
        let replies = endless.replies(1)
        expectEqual(replies.map(\.ok), [false])
        expect(replies.first?.error?.contains("16 KB") == true)
        expect(endless.wasHungUp)
        expect(running.isAnswering)
    }

    test("helper: a client that hangs up its sending side still gets its answer")
    {
        let running = RunningHelper(helper)
        let raw = RawConnection(running.socketPath)
        raw.send(statusLine)
        shutdown(raw.descriptor, SHUT_WR)
        expectEqual(raw.replies(1).map(\.ok), [true])
    }

    test("helper: silent, greedy and vanished clients never hold up the loop or the others")
    {
        let running = RunningHelper(helper)
        _ = running.set(TundraSettings(mode: .fullBlast))
        let silent = (0..<40).map { _ in RawConnection(running.socketPath) }
        let halfway = RawConnection(running.socketPath)
        halfway.send("{\"version\":1,")
        let greedy = RawConnection(running.socketPath)
        greedy.send(Data(String(repeating: statusLine, count: 3000).utf8))
        for _ in 0..<20
        {
            RawConnection(running.socketPath).send(statusLine)
        }

        var slowest = 0.0
        for _ in 0..<20
        {
            let started = Date()
            let status = running.status
            slowest = max(slowest, Date().timeIntervalSince(started))
            expect((status?.secondsSinceRound ?? 99) < 1.6, "the loop is late: \(status?.secondsSinceRound ?? 99)")
            usleep(100_000)
        }
        expect(slowest < 0.5, "slowest answer \(slowest)")
        expectEqual(running.state?.fans.map(\.target), [5616, 5200])
        withExtendedLifetime((silent, halfway, greedy)) {}
    }

    test("helper: many clients at once all get whole answers")
    {
        let running = RunningHelper(helper)
        let path = running.socketPath
        let lock = NSLock()
        var good = 0
        DispatchQueue.concurrentPerform(iterations: 12)
        { index in
            for turn in 0..<15
            {
                let speed = Double(2000 + index * 100 + turn)
                let request = turn % 3 == 0 ? Request(request: .set, settings: customSettings(fixedPlan(speed), fixedPlan(speed)))
                                            : Request(request: .status)
                if case .success(let status) = HelperClient(path: path).exchange(request), status.fans.count == 2
                {
                    lock.withLock { good += 1 }
                }
            }
        }
        expectEqual(good, 180)
        let speed = running.status?.settings.fans[0].fixedSpeed
        expect(waitUntil { running.state?.fans[0].target == speed })
    }

    test("helper: the socket is private to its owner")
    {
        let running = RunningHelper(helper)
        var details = stat()
        expectEqual(lstat(running.socketPath, &details), 0)
        expectEqual(details.st_mode & 0o777, 0o600)
        expectEqual(details.st_uid, getuid())
    }

    test("helper: refuses to share a socket, or to replace a file that is not one")
    {
        let running = RunningHelper(helper)
        func launch(socket: String) -> Int32
        {
            let second = Process()
            second.executableURL = URL(fileURLWithPath: helper)
            second.arguments = ["--simulate", "--socket", socket, "--settings", "\(running.folder)/other.json"]
            second.standardError = FileHandle.nullDevice
            try? second.run()
            second.waitUntilExit()
            return second.terminationStatus
        }
        expectEqual(launch(socket: running.socketPath), 1)
        expect(running.isAnswering, "the first one is unharmed")

        let precious = "\(running.folder)/precious"
        try Data("keep me".utf8).write(to: URL(fileURLWithPath: precious))
        expectEqual(launch(socket: precious), 1)
        expectEqual(FileManager.default.contents(atPath: precious), Data("keep me".utf8))
        expectEqual(launch(socket: "/tmp/" + String(repeating: "x", count: 200)), 1)
    }

    test("helper: settings that cannot be saved are still used, with a warning")
    {
        let running = RunningHelper(helper)
        { new in
            try? FileManager.default.createDirectory(atPath: new.settingsPath, withIntermediateDirectories: true)
        }
        _ = running.set(TundraSettings(mode: .fullBlast))
        expectEqual(running.state?.fans.map(\.target), [5616, 5200])
        expect(running.status?.warnings.map(\.kind).contains(.settingsFile) == true)
    }

    test("helper: a processor stuck at 97 brings in the heat protection within seconds")
    {
        let running = RunningHelper(helper, ["--simulate-heat"])
        _ = running.set(customSettings(fixedPlan(2000), fixedPlan(2000)))
        expect(waitUntil(8) { running.status?.warnings.map(\.kind) == [.heatProtection] })
        expect(waitUntil { running.state?.fans.map(\.target) == [5616, 5200] })
    }

    test("helper: --check says yes or no with a reason, for every kind of Mac")
    {
        for mac in PretendMac.allCases
        {
            let check = Process()
            let output = Pipe()
            check.executableURL = URL(fileURLWithPath: helper)
            check.arguments = ["--check", "--simulate", "--simulate-mac", mac.rawValue]
            check.standardOutput = output
            try check.run()
            check.waitUntilExit()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let isFine = mac != .noFan && mac != .desktop
            expectEqual(check.terminationStatus, isFine ? 0 : 1, mac.rawValue)
            expect(text.count > 20 && text.split(separator: "\n").count == 1, text)
        }
    }

    test("helper: an M4 is waited for, then run, then given back with its Ftst")
    {
        let running = RunningHelper(helper, ["--simulate-mac", "m4"])
        let answer = try running.set(plainSettings(.fullBlast, fans: 2)).get()
        expectEqual(answer.warnings.map(\.kind), [.waiting])
        expectEqual(running.state?.isHoldingOffMacOS, true)
        expect(waitUntil(8) { running.state?.fans.map(\.target) == [7826, 7826] && running.state?.fans.map(\.isManual) == [true, true] })
        expect(waitUntil { running.status?.warnings == [] })
        expectEqual(running.end(with: SIGTERM), 0)
        expectEqual(running.state?.fans.map(\.isManual), [false, false])
        expectEqual(running.state?.isHoldingOffMacOS, false)
    }

    test("helper: SIGTERM while still waiting for an M4 puts Ftst back")
    {
        let running = RunningHelper(helper, ["--simulate-mac", "m4-stubborn"])
        _ = running.set(plainSettings(.fullBlast, fans: 2))
        expectEqual(running.state?.isHoldingOffMacOS, true)
        expectEqual(running.end(with: SIGTERM), 0)
        expectEqual(running.state?.isHoldingOffMacOS, false)
    }

    test("helper: Macs that cannot go past Apple's limit, or have one fan or none, say so")
    {
        let one = RunningHelper(helper, ["--simulate-mac", "m1-one-fan"])
        expectEqual(one.status?.fans.count, 1)
        expectEqual(one.set(plainSettings(.beyondLimit, fans: 1)), .failure(.refused(SettingsProblem.beyondNotOffered.text)))
        expectEqual(try one.set(plainSettings(.fullBlast, fans: 1)).get().fans.count, 1)
        expectEqual(one.state?.fans.map(\.target), [7199])

        let none = RunningHelper(helper, ["--simulate-mac", "no-fan"])
        expectEqual(none.status?.fans, [])
        expectEqual(none.status?.canWrite, false)
        expect(none.status?.sensors.isEmpty == false)
    }

    test("app: a helper that accepts but never answers gives up after its patience, not later")
    {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let deaf = try UnixSocket.open()
        defer { close(deaf) }
        _ = try UnixSocket.withAddress("\(folder)/deaf") { bind(deaf, $0, $1) }
        listen(deaf, 4)
        let started = Date()
        expectEqual(HelperClient(path: "\(folder)/deaf", patience: 0.5).exchange(Request(request: .status)), .failure(.silent))
        let took = Date().timeIntervalSince(started)
        expect(took > 0.4 && took < 1.5, "\(took)")
        chmod("\(folder)/deaf", 0)
        expectEqual(HelperClient(path: "\(folder)/deaf").exchange(Request(request: .status)), .failure(.notAllowed))
    }

    test("app: a refusal is passed on in words")
    {
        let running = RunningHelper(helper)
        let answer = running.set(customSettings(FanPlan(curve: FanCurve(sensor: "TCMX"))))
        expectEqual(answer, .failure(.refused("There is no sensor called TCMX.")))
    }
}
