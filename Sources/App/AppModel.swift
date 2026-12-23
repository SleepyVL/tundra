import Foundation
import Observation

@MainActor
@Observable
final class AppModel
{
    static let stuckAfter: Double = 5

    let client: HelperClient
    private(set) var status: HelperStatus?
    private(set) var problem: HelperProblem?
    private(set) var refusal: String?
    private var edited: TundraSettings?
    private var sending: Task<Void, Never>?
    private var polling: Task<Void, Never>?

    @ObservationIgnored var isBeingWatched: () -> Bool = { false }

    init(client: HelperClient)
    {
        self.client = client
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
        var list = status.warnings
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
                try? await Task.sleep(for: .seconds(pause))
            }
        }
    }

    func refresh() async
    {
        take(await client.send(Request(request: .status)))
    }

    private func take(_ answer: Result<HelperStatus, HelperProblem>)
    {
        switch answer
        {
        case .success(let new):
            status = new
            problem = nil
        case .failure(let failure):
            status = nil
            problem = failure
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
        refusal = nil
        sending?.cancel()
        sending = Task
        {
            try? await Task.sleep(for: .seconds(delay))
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
