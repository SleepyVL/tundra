import Foundation

struct HeatGuard
{
    static let hotFor: TimeInterval = 5
    static let coolFor: TimeInterval = 30

    let marks: HeatMarks
    private(set) var isActive = false
    private var hotSince: TimeInterval?
    private var belowHotSince: TimeInterval?
    private var coolSince: TimeInterval?

    init(marks: HeatMarks)
    {
        self.marks = marks
    }

    mutating func update(temperature: Double?, now: TimeInterval)
    {
        guard let temperature else
        {
            coolSince = nil
            belowHotSince = nil
            return
        }
        if temperature >= marks.hot
        {
            hotSince = hotSince ?? now
            belowHotSince = nil
        }
        else
        {
            let since = belowHotSince ?? now
            belowHotSince = since
            if now - since >= Self.hotFor
            {
                hotSince = nil
            }
        }
        if temperature < marks.cool
        {
            coolSince = coolSince ?? now
        }
        else
        {
            coolSince = nil
        }

        if !isActive, temperature >= marks.hot, let hotSince, now - hotSince >= Self.hotFor
        {
            isActive = true
        }
        else if isActive, let coolSince, now - coolSince >= Self.coolFor
        {
            isActive = false
        }
    }
}
