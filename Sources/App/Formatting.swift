import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable
{
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var name: String
    {
        self == .celsius ? "Celsius" : "Fahrenheit"
    }

    func value(_ celsius: Double) -> Double
    {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }

    func text(_ celsius: Double?) -> String
    {
        celsius.map { "\(Int(value($0).rounded()))°" } ?? "--"
    }

    func spoken(_ celsius: Double?) -> String
    {
        celsius.map { "\(Int(value($0).rounded())) degrees \(name)" } ?? "not available"
    }
}

enum MenuBarContent: String, CaseIterable, Identifiable
{
    case both
    case temperature
    case speed
    case iconOnly

    var id: String { rawValue }

    var name: String
    {
        switch self
        {
        case .both:
            return "Temperature and fan speed"
        case .temperature:
            return "Temperature"
        case .speed:
            return "Fan speed"
        case .iconOnly:
            return "Icon only"
        }
    }

    func text(for status: HelperStatus?, unit: TemperatureUnit) -> String
    {
        guard let status, self != .iconOnly else
        {
            return ""
        }
        var parts: [String] = []
        if self != .speed
        {
            parts.append(unit.text(status.temperature(.hottestCore)))
        }
        if self != .temperature
        {
            parts.append(Format.speed(status.fans.compactMap(\.speed).max()))
        }
        return parts.joined(separator: "  ")
    }
}

enum Format
{
    static func speed(_ speed: Double?) -> String
    {
        speed.map { "\(Int($0).formatted(.number.locale(Locale(identifier: "en_GB")))) rpm" } ?? "-- rpm"
    }

    static func share(_ value: Double, from low: Double, to high: Double) -> Double
    {
        guard high > low, value.isFinite else
        {
            return 0
        }
        return min(max((value - low) / (high - low), 0), 1)
    }

    static func installCommand(bundlePath: String) -> String
    {
        let script = "\(bundlePath)/Contents/Resources/install.sh"
        return "sudo '\(script.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    static func fanName(_ index: Int) -> String
    {
        index == 0 ? "Left fan" : "Right fan"
    }
}

extension FanMode
{
    var name: String
    {
        switch self
        {
        case .automatic:
            return "Automatic"
        case .fullBlast:
            return "Full blast"
        case .beyondLimit:
            return "Beyond Apple's limit"
        case .custom:
            return "Custom"
        }
    }

    var explanation: String
    {
        switch self
        {
        case .automatic:
            return "macOS decides, as if Tundra were not here."
        case .fullBlast:
            return "Both fans at the fastest speed Apple allows."
        case .beyondLimit:
            return "Faster than Apple allows. Louder, and may wear the fans out sooner."
        case .custom:
            return "Your own fixed speed or temperature curve for each fan."
        }
    }

    var symbol: String
    {
        switch self
        {
        case .automatic:
            return "laptopcomputer"
        case .fullBlast:
            return "fan.fill"
        case .beyondLimit:
            return "exclamationmark.triangle.fill"
        case .custom:
            return "slider.horizontal.3"
        }
    }
}
