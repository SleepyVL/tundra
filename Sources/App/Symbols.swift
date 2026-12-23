import AppKit

enum Symbol
{
    private static let olderNames: [String: [String]] = [
        "fan": ["fanblades"],
        "fan.fill": ["fanblades.fill"],
        "fan.slash": ["fanblades.slash", "exclamationmark.circle"],
        "thermometer.medium": ["thermometer"],
        "thermometer.high": ["thermometer.sun.fill"]
    ]

    static func name(_ wanted: String, exists: (String) -> Bool = isOnThisMac) -> String
    {
        ([wanted] + (olderNames[wanted] ?? [])).first(where: exists) ?? "circle"
    }

    static func isOnThisMac(_ name: String) -> Bool
    {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }
}
