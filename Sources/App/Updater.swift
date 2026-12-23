import Foundation

@MainActor
final class Updater: ObservableObject
{
    static let longestTimer: TimeInterval = 15 * 60
    nonisolated static let settlingTime: TimeInterval = 30

    @Published private(set) var rules: UpdateRules
    @Published private(set) var isLooking = false
    @Published private(set) var answer: UpdateAnswer?
    @Published var isOn: Bool
    {
        didSet
        {
            if isOn != oldValue
            {
                save(isOn, rules.memory)
                switchChanged()
            }
        }
    }

    var ask: (Release, _ isByHand: Bool) -> Void = { _, _ in }

    private let now: () -> TimeInterval
    private let fetch: @Sendable () async -> UpdateAnswer
    private let save: (Bool, UpdateMemory) -> Void
    private var isByHand = false
    private var looking: Task<Void, Never>?
    private var timer: Timer?

    init(rules: UpdateRules, isOn: Bool, now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 },
         save: @escaping (Bool, UpdateMemory) -> Void, fetch: @escaping @Sendable () async -> UpdateAnswer)
    {
        self.rules = rules
        self.isOn = isOn
        self.now = now
        self.save = save
        self.fetch = fetch
    }

    var isWaiting: Bool
    {
        timer?.isValid == true
    }

    func start(after settling: TimeInterval = settlingTime)
    {
        plan(atLeast: settling)
    }

    func lookIfDue()
    {
        guard isOn else
        {
            return
        }
        if rules.wait(at: now()) > 0
        {
            plan()
        }
        else
        {
            look()
        }
    }

    func lookNow()
    {
        isByHand = true
        look()
    }

    func skip(_ release: Release)
    {
        rules.skip(release)
        save(isOn, rules.memory)
    }

    func keepOffering()
    {
        rules.keepOffering()
        save(isOn, rules.memory)
    }

    private func look()
    {
        guard looking == nil else
        {
            return
        }
        timer?.invalidate()
        isLooking = true
        looking = Task
        { [weak self, fetch] in
            let answer = await fetch()
            if !Task.isCancelled
            {
                self?.take(answer)
            }
        }
    }

    private func take(_ new: UpdateAnswer)
    {
        let wasByHand = isByHand
        stopLooking()
        let release = rules.take(new, at: now(), isByHand: wasByHand)
        if wasByHand || new != .unreachable
        {
            answer = new
        }
        save(isOn, rules.memory)
        plan()
        if let release
        {
            ask(release, wasByHand)
        }
    }

    private func stopLooking()
    {
        looking = nil
        isLooking = false
        isByHand = false
    }

    private func switchChanged()
    {
        if !isOn && !isByHand
        {
            looking?.cancel()
            stopLooking()
        }
        plan()
    }

    private func plan(atLeast shortest: TimeInterval = 5)
    {
        timer?.invalidate()
        guard isOn, looking == nil else
        {
            return
        }
        let pause = min(max(rules.wait(at: now()), shortest), Self.longestTimer)
        let timer = Timer(timeInterval: pause, repeats: false)
        { [weak self] _ in
            MainActor.assumeIsolated
            {
                self?.lookIfDue()
            }
        }
        timer.tolerance = pause / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

extension Updater
{
    static func pretending(_ kind: String) -> Updater?
    {
        guard let current = ReleaseVersion(Tundra.version), let answer = pretendAnswer(kind) else
        {
            return nil
        }
        return Updater(rules: UpdateRules(current: current), isOn: true, save: { _, _ in }, fetch: { answer })
    }

    static func pretendAnswer(_ kind: String) -> UpdateAnswer?
    {
        switch kind
        {
        case "none":
            return .nothingNewer
        case "offline":
            return .unreachable
        default:
            guard let version = ReleaseVersion(kind), let page = ReleaseSite.page(for: version) else
            {
                return nil
            }
            return Release(version: version, page: page, download: page).map(UpdateAnswer.newer)
        }
    }
}

enum UpdateWords
{
    static let promise = "Asks GitHub once a day whether there is a newer Tundra. Sends nothing about you or your Mac."
    static let question = "Do you want to download it?"
    static let whatHappens = "It downloads in your browser. Tundra never replaces itself."

    static func title(_ version: ReleaseVersion) -> String
    {
        "Tundra \(version.text) is available"
    }

    static func have(_ current: ReleaseVersion) -> String
    {
        "You have \(current.text)."
    }

    static func state(_ rules: UpdateRules, answer: UpdateAnswer?, isLooking: Bool) -> String
    {
        if isLooking
        {
            return "Looking for a newer version"
        }
        if answer == .unreachable
        {
            return "Could not reach GitHub. Try again later."
        }
        if let newer = rules.newer
        {
            let news = "\(title(newer.version)). \(have(rules.current))"
            return rules.offered == nil ? "\(title(newer.version)). You skipped it." : news
        }
        return answer == nil ? "You have Tundra \(rules.current.text)" : "Tundra \(rules.current.text) is the newest version"
    }

    static func lastCheck(_ time: TimeInterval?) -> String
    {
        guard let time else
        {
            return "Not yet"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: Date(timeIntervalSince1970: time))
    }
}
