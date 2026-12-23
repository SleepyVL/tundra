import Foundation

struct HeatGuard
{
    static let hot: Double = 95
    static let hotFor: TimeInterval = 5
    static let cool: Double = 85
    static let coolFor: TimeInterval = 30

    private(set) var isActive = false
    private var hotSince: TimeInterval?
    private var coolSince: TimeInterval?

    mutating func update(temperature: Double?, now: TimeInterval)
    {
        guard let temperature else
        {
            coolSince = nil
            return
        }
        if temperature >= Self.hot
        {
            hotSince = hotSince ?? now
        }
        else
        {
            hotSince = nil
        }
        if temperature < Self.cool
        {
            coolSince = coolSince ?? now
        }
        else
        {
            coolSince = nil
        }

        if !isActive, let hotSince, now - hotSince >= Self.hotFor
        {
            isActive = true
        }
        else if isActive, let coolSince, now - coolSince >= Self.coolFor
        {
            isActive = false
        }
    }
}
