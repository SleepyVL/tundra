import Foundation

final class LocalReader: @unchecked Sendable
{
    private let queue = DispatchQueue(label: "uk.stewart.tundra.reader", qos: .userInitiated)
    private let open: () throws -> MacFans
    private var controller: FanController?
    private var needsHelper = false

    init(_ open: @escaping () throws -> MacFans = { try MacFans.thisMac(isRoot: false) })
    {
        self.open = open
    }

    func read() async -> HelperStatus?
    {
        await withCheckedContinuation
        { continuation in
            queue.async
            {
                continuation.resume(returning: self.readNow())
            }
        }
    }

    func readNow() -> HelperStatus?
    {
        guard !needsHelper, let controller = controller ?? look() else
        {
            return nil
        }
        controller.round(now: ProcessInfo.processInfo.systemUptime)
        return controller.status()
    }

    private func look() -> FanController?
    {
        guard let mac = try? open() else
        {
            return nil
        }
        guard mac.lookingOnlyReason != nil else
        {
            needsHelper = true
            return nil
        }
        let new = FanController(hardware: mac, version: Tundra.helperVersion)
        if mac.sensorProblem == nil
        {
            controller = new
        }
        return new
    }
}
