import Foundation

@MainActor
final class AppModel: ObservableObject
{
    static let stuckAfter: Double = 5

    let client: HelperClient
    @Published private(set) var status: HelperStatus?
    @Published private(set) var problem: HelperProblem?
    @Published private(set) var refusal: String?
    @Published private(set) var isReadingItself = false
    @Published private var edited: TundraSettings?
    private let reader: LocalReader?
    private var sending: Task<Void, Never>?
    private var polling: Task<Void, Never>?

    var isBeingWatched: () -> Bool = { false }

    init(client: HelperClient, reader: LocalReader?)
    {
        self.client = client
        self.reader = reader
    }

    var settings: TundraSettings
    {
        edited ?? status?.settings ?? TundraSettings()
    }

    var canChange: Bool
    {
        status?.canWrite == true
    }

    var installCommand: String?
    {
        client.isStandard ? Format.installCommand(bundlePath: Bundle.main.bundlePath) : nil
    }

    var isOldHelper: Bool
    {
        status.map { $0.helperVersion != Tundra.version } ?? false
    }

    var warnings: [Warning]
    {
        guard let status else
        {
            return []
        }
        var list = status.warnings.filter { !status.fans.isEmpty || $0.kind != .readOnly }
        if status.secondsSinceRound > Self.stuckAfter
        {
            list.insert(Warning(kind: .writeFailed, text: "The helper is running but has not checked the fans for \(Int(status.secondsSinceRound)) seconds."), at: 0)
        }
        return list
    }

    func startPolling()
    {
        polling = Task
        { [weak self] in
            while !Task.isCancelled
            {
                await self?.refresh()
                let pause = self?.isBeingWatched() == true ? 1.0 : 2.0
                await Self.pause(pause)
            }
        }
    }

    func refresh() async
    {
        if let status = await reader?.read()
        {
            set(\.isReadingItself, to: true)
            take(.success(status))
            return
        }
        set(\.isReadingItself, to: false)
        take(await client.send(Request(request: .status)))
    }

    static func pause(_ seconds: Double) async
    {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func take(_ answer: Result<HelperStatus, HelperProblem>)
    {
        switch answer
        {
        case .success(let new):
            set(\.status, to: new)
            set(\.problem, to: nil)
        case .failure(let failure):
            set(\.status, to: nil)
            set(\.problem, to: failure)
        }
    }

    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, Value>, to new: Value)
    {
        if self[keyPath: path] != new
        {
            self[keyPath: path] = new
        }
    }

    func choose(_ mode: FanMode)
    {
        change { $0.mode = mode }
    }

    func change(after delay: Double = 0, _ edit: (inout TundraSettings) -> Void)
    {
        guard canChange else
        {
            return
        }
        var new = settings
        edit(&new)
        edited = new
        set(\.refusal, to: nil)
        sending?.cancel()
        sending = Task
        {
            await Self.pause(delay)
            guard !Task.isCancelled else
            {
                return
            }
            let answer = await client.send(Request(request: .set, settings: new))
            if case .failure(.refused(let reason)) = answer
            {
                refusal = reason
            }
            else
            {
                take(answer)
            }
            if !Task.isCancelled
            {
                edited = nil
            }
        }
    }

    func tryAgain()
    {
        change { _ in }
    }
}
