struct Check: Equatable
{
    var text: String
    var isFine: Bool

    init(_ mac: MacFans)
    {
        if let reason = mac.lookingOnlyReason ?? mac.sensorProblem
        {
            text = reason
            isFine = false
        }
        else if mac.readOnlyReason != nil
        {
            text = "This Mac's fans look controllable. Run this with sudo to be sure."
            isFine = false
        }
        else
        {
            text = "Tundra can control \(FanNames.all(mac.abilities.fanCount)) of this Mac."
            isFine = true
        }
    }
}
