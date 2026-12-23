import Foundation

private let ours = "https://github.com/SleepyVL/tundra/releases/"
private let day = UpdateRules.timeBetweenChecks
private let start: TimeInterval = 1_800_000_000

private func version(_ text: String) -> ReleaseVersion
{
    ReleaseVersion(text)!
}

private func release(_ text: String) -> Release
{
    let page = URL(string: "\(ours)tag/v\(text)")!
    return Release(version: version(text), page: page, download: page)!
}

private func rules(_ memory: UpdateMemory = UpdateMemory()) -> UpdateRules
{
    UpdateRules(current: version("1.2"), memory: memory)
}

private func answer(_ tag: String = "v1.3", page: String = "\(ours)tag/v1.3", assets: [(String, String)] = [],
                    extra: [String: Any] = [:], status: Int = 200) -> UpdateAnswer
{
    var fields: [String: Any] = ["tag_name": tag, "html_url": page, "draft": false, "prerelease": false, "body": "<b>notes</b>",
                                 "assets": assets.map { ["name": $0.0, "browser_download_url": $0.1] }]
    fields.merge(extra) { $1 }
    let body = try! JSONSerialization.data(withJSONObject: fields)
    return UpdateAnswer(status: status, body: body, current: version("1.2"))
}

private func download(_ answer: UpdateAnswer) -> String?
{
    guard case .newer(let release) = answer else
    {
        return nil
    }
    return release.download.absoluteString
}

@MainActor
func releaseTests()
{
    test("release: tags with and without a v are read, and shown as plain numbers")
    {
        expectEqual(ReleaseVersion("v1.2")?.text, "1.2")
        expectEqual(ReleaseVersion("V1.2.1")?.text, "1.2.1")
        expectEqual(ReleaseVersion("1.10")?.text, "1.10")
        expectEqual(ReleaseVersion("2")?.text, "2")
    }

    test("release: junk tags are not versions")
    {
        for tag in ["", "v", "vv1.2", "1.", ".1", "1..2", "1.2-beta", "1.2 ", " 1.2", "latest", "-1.2", "+1.2", "1.02", "1.2.3.4.5",
                    "1.9999999", "99999999999999999999", "1.²", "١.٢", "1,2", "v1.2\n", "0x1", "1e3"]
        {
            expect(ReleaseVersion(tag) == nil, tag)
        }
    }

    test("release: versions are compared as numbers, not as text")
    {
        let sorted = ["0.9", "1.1", "1.2", "1.2.1", "1.9", "1.10", "1.10.0.1", "2"].map(version)
        expectEqual(sorted.reversed().sorted().map(\.text), sorted.map(\.text))
        expect(version("1.10") > version("1.9"))
        expectEqual(version("1.2"), version("1.2.0"))
        expect(!(version("1.2.0") > version("1.2")))
    }

    test("release: only a newer one counts")
    {
        expectEqual(download(answer("v1.3")), "\(ours)tag/v1.3")
        for tag in ["v1.2", "1.2.0", "v1.1", "0.9", "nonsense", "v1.3-beta"]
        {
            expectEqual(answer(tag), .nothingNewer, tag)
        }
        expectEqual(answer(extra: ["draft": true]), .nothingNewer)
        expectEqual(answer(extra: ["prerelease": true]), .nothingNewer)
    }

    test("release: the zip is preferred, then the page")
    {
        let zip = "\(ours)download/v1.3/Tundra-1.3.zip"
        expectEqual(download(answer(assets: [("notes.txt", "\(ours)download/v1.3/notes.txt"), ("Tundra-1.3.ZIP", zip)])), zip)
        expectEqual(download(answer(assets: [("notes.txt", "\(ours)download/v1.3/notes.txt")])), "\(ours)tag/v1.3")
        expectEqual(download(answer(assets: [("Tundra.zip", "https://example.com/Tundra.zip")])), "\(ours)tag/v1.3")
        expectEqual(download(answer(assets: [("Tundra.zip", "https://example.com/Tundra.zip"), ("Tundra-1.3.zip", zip)])), zip)
    }

    test("release: links that lead anywhere else are ignored")
    {
        for link in ["http://github.com/SleepyVL/tundra/releases/tag/v1.3", "https://github.com.evil.com/SleepyVL/tundra/releases/tag/v1.3",
                     "https://evil.com/SleepyVL/tundra/releases/tag/v1.3", "https://github.com/Someone/tundra/releases/tag/v1.3",
                     "https://github.com/SleepyVL/tundra", "https://github.com/SleepyVL/tundra/releases", ours,
                     "\(ours)../../../Someone/x.zip", "\(ours)%2e%2e/%2e%2e/x.zip", "\(ours)..%2f..%2fx.zip", "\(ours)..%5cx.zip",
                     "https://user@github.com/SleepyVL/tundra/releases/tag/v1.3", "https://github.com@evil.com/SleepyVL/tundra/releases/tag/v1.3",
                     "https://github.com:8443/SleepyVL/tundra/releases/tag/v1.3", "\(ours)tag/v1.3?next=evil", "\(ours)tag/v1.3#x",
                     "file:///Applications/Calculator.app", "javascript:alert(1)", "/SleepyVL/tundra/releases/tag/v1.3", ""]
        {
            expectEqual(answer(page: link), .nothingNewer, link)
        }
    }

    test("release: redirects stay with GitHub")
    {
        for (link, isFine) in [("https://api.github.com/repositories/1/releases/latest", true), ("https://github.com/x", true),
                               ("http://api.github.com/x", false), ("https://githubusercontent.com/x", false),
                               ("https://api.github.com.evil.com/x", false), ("https://api.github.com:444/x", false),
                               ("https://a:b@api.github.com/x", false)]
        {
            expectEqual(ReleaseSite.mayFollow(URL(string: link)!), isFine, link)
        }
    }

    test("release: nothing published is not a failure, and a bad answer is")
    {
        expectEqual(UpdateAnswer(status: 404, body: Data(), current: version("1.2")), .nothingNewer)
        for status in [0, 204, 301, 403, 429, 500]
        {
            expectEqual(answer(status: status), .unreachable, "\(status)")
        }
        for body in ["", "null", "[]", "{}", "<html>", "{\"tag_name\":13,\"html_url\":\"\(ours)tag/v1.3\"}"]
        {
            expectEqual(UpdateAnswer(status: 200, body: Data(body.utf8), current: version("1.2")), .unreachable, body)
        }
        expectEqual(answer(extra: ["body": String(repeating: "x", count: ReleaseSite.longestAnswer)]), .unreachable)
    }
}

@MainActor
func updateRuleTests()
{
    test("updates: asked at once the first time, then once a day")
    {
        var rules = rules()
        expectEqual(rules.wait(at: start), 0)
        expect(rules.take(.nothingNewer, at: start, isByHand: false) == nil)
        expectEqual(rules.wait(at: start + 60), day - 60)
        expectEqual(rules.wait(at: start + day), 0)
        expectEqual(rules.wait(at: start + 9 * day), 0)
    }

    test("updates: the last check is remembered across a restart")
    {
        var before = rules()
        _ = before.take(.newer(release("1.3")), at: start, isByHand: false)
        let saved = try JSONEncoder().encode(before.memory)
        var after = rules(try JSONDecoder().decode(UpdateMemory.self, from: saved))
        expectEqual(after.wait(at: start + 100), day - 100)
        expectEqual(after.offered, release("1.3"))
        expect(after.take(.newer(release("1.3")), at: start + day, isByHand: false) == nil)
    }

    test("updates: a clock that jumps back does not stop the checks")
    {
        var rules = rules(UpdateMemory(lastCheck: start + 400 * day))
        expectEqual(rules.wait(at: start), 0)
        _ = rules.take(.unreachable, at: start + 400 * day, isByHand: false)
        expectEqual(rules.wait(at: start), 0)
        _ = rules.take(.nothingNewer, at: start, isByHand: false)
        expectEqual(rules.wait(at: start), day)
    }

    test("updates: failures are tried again later and later, never more than 6 hours apart")
    {
        var rules = rules()
        var now = start
        var waits: [TimeInterval] = []
        for _ in 1...8
        {
            expect(rules.take(.unreachable, at: now, isByHand: false) == nil)
            waits.append(rules.wait(at: now) / 60)
            now += rules.wait(at: now)
        }
        expectEqual(waits, [10, 20, 40, 80, 160, 320, 360, 360])
        expectEqual(rules.memory.lastCheck, nil)
        _ = rules.take(.nothingNewer, at: now, isByHand: false)
        _ = rules.take(.unreachable, at: now + day, isByHand: false)
        expectEqual(rules.wait(at: now + day), 600)
    }

    test("updates: a failed check by hand does not bring the next one forward")
    {
        var rules = rules()
        _ = rules.take(.nothingNewer, at: start, isByHand: false)
        _ = rules.take(.unreachable, at: start + 100, isByHand: true)
        expectEqual(rules.wait(at: start + 100), day - 100)
    }

    test("updates: each version is asked about once")
    {
        var rules = rules()
        expectEqual(rules.take(.newer(release("1.3")), at: start, isByHand: false), release("1.3"))
        rules.keepOffering()
        expect(rules.take(.newer(release("1.3")), at: start + day, isByHand: false) == nil)
        expectEqual(rules.offered, release("1.3"))
        expectEqual(rules.take(.newer(release("1.4")), at: start + 2 * day, isByHand: false), release("1.4"))
    }

    test("updates: a skipped version is quiet until a newer one")
    {
        var rules = rules()
        _ = rules.take(.newer(release("1.4")), at: start, isByHand: false)
        rules.skip(release("1.4"))
        expect(rules.offered == nil)
        expectEqual(rules.newer, release("1.4"))
        for older in ["1.4", "1.3"]
        {
            expect(rules.take(.newer(release(older)), at: start + day, isByHand: false) == nil)
            expect(rules.offered == nil, older)
        }
        expectEqual(rules.take(.newer(release("1.4.1")), at: start + 2 * day, isByHand: false), release("1.4.1"))
        expectEqual(rules.offered, release("1.4.1"))
    }

    test("updates: asking by hand shows a skipped version, and Not Now brings the notice back")
    {
        var rules = rules()
        _ = rules.take(.newer(release("1.3")), at: start, isByHand: false)
        rules.skip(release("1.3"))
        expectEqual(rules.take(.newer(release("1.3")), at: start + 5, isByHand: true), release("1.3"))
        expect(rules.offered == nil)
        rules.keepOffering()
        expectEqual(rules.offered, release("1.3"))
    }

    test("updates: the notice goes when the version is installed or withdrawn")
    {
        let memory = UpdateMemory(lastCheck: start, found: release("1.3"), asked: version("1.3"))
        expect(UpdateRules(current: version("1.3"), memory: memory).offered == nil)
        var rules = rules(memory)
        expectEqual(rules.offered, release("1.3"))
        _ = rules.take(.unreachable, at: start + day, isByHand: false)
        expectEqual(rules.offered, release("1.3"))
        _ = rules.take(.nothingNewer, at: start + day + 600, isByHand: false)
        expect(rules.offered == nil)
    }

    test("updates: a remembered link is checked again before it is offered")
    {
        let good = try JSONEncoder().encode(UpdateMemory(found: release("1.3")))
        let bad = String(decoding: good, as: UTF8.self).replacingOccurrences(of: "SleepyVL", with: "Someone")
        let swapped = try JSONDecoder().decode(UpdateMemory.self, from: Data(bad.utf8))
        let untouched = try JSONDecoder().decode(UpdateMemory.self, from: good)
        expect(rules(swapped).offered == nil)
        expectEqual(rules(untouched).offered, release("1.3"))
    }
}

private final class Counter: @unchecked Sendable
{
    var count = 0
    var answer = UpdateAnswer.nothingNewer
    var isSlow = false
}

@MainActor
private final class UpdaterBench
{
    let network = Counter()
    var now = start
    var asked: [String] = []
    var saved: (isOn: Bool, memory: UpdateMemory)?
    let updater: Updater

    init(isOn: Bool = true, memory: UpdateMemory = UpdateMemory())
    {
        let network = network
        var clock: () -> TimeInterval = { start }
        var save: (Bool, UpdateMemory) -> Void = { _, _ in }
        updater = Updater(rules: rules(memory), isOn: isOn, now: { clock() }, save: { save($0, $1) }, fetch:
        { @MainActor in
            network.count += 1
            while network.isSlow && !Task.isCancelled
            {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            return network.answer
        })
        clock = { [unowned self] in self.now }
        save = { [unowned self] in self.saved = ($0, $1) }
        updater.ask = { [unowned self] in self.asked.append("\($0.version.text)\($1 ? " by hand" : "")") }
    }

    func settle()
    {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
}

@MainActor
func updaterTests()
{
    test("updater: looks when it is due, asks once, saves, and waits for the next day")
    {
        let bench = UpdaterBench()
        bench.network.answer = .newer(release("1.3"))
        bench.updater.start()
        expectEqual(bench.network.count, 0)
        for hour in 0...48
        {
            bench.now = start + Double(hour) * 3600
            bench.updater.lookIfDue()
            bench.settle()
        }
        expectEqual(bench.network.count, 3)
        expectEqual(bench.asked, ["1.3"])
        expectEqual(bench.saved?.memory.lastCheck, start + 2 * day)
        expect(bench.updater.isWaiting)
    }

    test("updater: switched off, nothing is sent unless asked by hand")
    {
        let bench = UpdaterBench(isOn: false)
        bench.updater.start()
        bench.updater.lookIfDue()
        bench.settle()
        expect(!bench.updater.isWaiting)
        expectEqual(bench.network.count, 0)
        bench.updater.lookNow()
        bench.settle()
        expectEqual(bench.network.count, 1)
        expectEqual(bench.updater.answer, .nothingNewer)
        expect(!bench.updater.isWaiting)
        expectEqual(bench.saved?.isOn, false)
    }

    test("updater: switching off stops a check that is under way, and switching on starts again")
    {
        let bench = UpdaterBench()
        bench.network.answer = .newer(release("1.3"))
        bench.network.isSlow = true
        bench.updater.lookIfDue()
        bench.settle()
        expect(bench.updater.isLooking)
        bench.updater.isOn = false
        bench.settle()
        expect(!bench.updater.isLooking)
        expectEqual(bench.asked, [])
        expectEqual(bench.saved?.memory, UpdateMemory())
        bench.updater.isOn = true
        expect(bench.updater.isWaiting)
        expectEqual(bench.saved?.isOn, true)
    }

    test("updater: an automatic failure is silent, one by hand says so")
    {
        let bench = UpdaterBench()
        bench.network.answer = .unreachable
        bench.updater.lookIfDue()
        bench.settle()
        expectEqual(bench.network.count, 1)
        expect(bench.updater.answer == nil)
        bench.updater.lookIfDue()
        bench.settle()
        expectEqual(bench.network.count, 1)
        bench.updater.lookNow()
        bench.settle()
        expectEqual(bench.updater.answer, .unreachable)
        expectEqual(bench.asked, [])
    }

    test("updater: asking by hand joins a check that is already running")
    {
        let bench = UpdaterBench(memory: UpdateMemory(asked: version("1.3"), skipped: version("1.3")))
        bench.network.answer = .newer(release("1.3"))
        bench.network.isSlow = true
        bench.updater.lookIfDue()
        bench.settle()
        bench.updater.lookNow()
        bench.updater.isOn = false
        bench.network.isSlow = false
        bench.settle()
        expectEqual(bench.network.count, 1)
        expectEqual(bench.asked, ["1.3 by hand"])
    }

    test("updater: every outcome is put in words")
    {
        var known = rules()
        expectEqual(UpdateWords.state(known, answer: nil, isLooking: false), "You have Tundra 1.2")
        expectEqual(UpdateWords.state(known, answer: nil, isLooking: true), "Looking for a newer version")
        expectEqual(UpdateWords.state(known, answer: .nothingNewer, isLooking: false), "Tundra 1.2 is the newest version")
        expectEqual(UpdateWords.state(known, answer: .unreachable, isLooking: false), "Could not reach GitHub. Try again later.")
        _ = known.take(.newer(release("1.3")), at: start, isByHand: true)
        expectEqual(UpdateWords.state(known, answer: .newer(release("1.3")), isLooking: false), "Tundra 1.3 is available. You have 1.2.")
        known.skip(release("1.3"))
        expectEqual(UpdateWords.state(known, answer: nil, isLooking: false), "Tundra 1.3 is available. You skipped it.")
        expectEqual(UpdateWords.lastCheck(nil), "Not yet")
    }

    test("updater: a pretend version needs no network")
    {
        expectEqual(Updater.pretendAnswer("9.9"), .newer(release("9.9")))
        expectEqual(Updater.pretendAnswer("none"), .nothingNewer)
        expectEqual(Updater.pretendAnswer("offline"), .unreachable)
        expect(Updater.pretending("nonsense") == nil)
    }
}
