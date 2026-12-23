import Foundation

struct UpdateMemory: Codable, Equatable, Sendable
{
    var lastCheck: TimeInterval?
    var found: Release?
    var asked: ReleaseVersion?
    var skipped: ReleaseVersion?
}

struct UpdateRules: Equatable, Sendable
{
    static let timeBetweenChecks: TimeInterval = 24 * 60 * 60
    static let firstRetry: TimeInterval = 10 * 60
    static let longestRetry: TimeInterval = 6 * 60 * 60

    let current: ReleaseVersion
    private(set) var memory: UpdateMemory
    private var failures = 0
    private var lastFailure: TimeInterval?

    init(current: ReleaseVersion, memory: UpdateMemory = UpdateMemory())
    {
        self.current = current
        self.memory = memory
        if memory.found?.isTrusted == false
        {
            self.memory.found = nil
        }
    }

    var newer: Release?
    {
        memory.found.flatMap { $0.version > current ? $0 : nil }
    }

    var offered: Release?
    {
        newer.flatMap { isSkipped($0) ? nil : $0 }
    }

    func wait(at now: TimeInterval) -> TimeInterval
    {
        max(left(of: Self.timeBetweenChecks, since: memory.lastCheck, at: now), left(of: retry, since: lastFailure, at: now))
    }

    mutating func take(_ answer: UpdateAnswer, at now: TimeInterval, isByHand: Bool) -> Release?
    {
        if answer == .unreachable
        {
            if !isByHand
            {
                failures += 1
                lastFailure = now
            }
            return nil
        }
        failures = 0
        lastFailure = nil
        memory.lastCheck = now
        memory.found = nil
        guard case .newer(let release) = answer, release.version > current else
        {
            return nil
        }
        memory.found = release
        guard isByHand || (release.version != memory.asked && !isSkipped(release)) else
        {
            return nil
        }
        memory.asked = release.version
        return release
    }

    mutating func skip(_ release: Release)
    {
        memory.skipped = release.version
    }

    mutating func keepOffering()
    {
        memory.skipped = nil
    }

    private func isSkipped(_ release: Release) -> Bool
    {
        memory.skipped.map { release.version <= $0 } ?? false
    }

    private var retry: TimeInterval
    {
        min(Self.firstRetry * pow(2, Double(min(failures, 10) - 1)), Self.longestRetry)
    }

    private func left(of pause: TimeInterval, since earlier: TimeInterval?, at now: TimeInterval) -> TimeInterval
    {
        guard let earlier, now >= earlier else
        {
            return 0
        }
        return max(earlier + pause - now, 0)
    }
}
