enum FanNames
{
    static func title(_ index: Int, of count: Int) -> String
    {
        switch count
        {
        case 1:
            return "Fan"
        case 2:
            return index == 0 ? "Left fan" : "Right fan"
        default:
            return "Fan \(index + 1)"
        }
    }

    static func inSentence(_ index: Int, of count: Int) -> String
    {
        switch count
        {
        case 1:
            return "the fan"
        case 2:
            return index == 0 ? "the left fan" : "the right fan"
        default:
            return "fan \(index + 1)"
        }
    }

    static func all(_ count: Int) -> String
    {
        switch count
        {
        case 1:
            return "the fan"
        case 2:
            return "both fans"
        default:
            return "all the fans"
        }
    }
}

extension String
{
    var startingSentence: String
    {
        prefix(1).uppercased() + dropFirst()
    }
}
