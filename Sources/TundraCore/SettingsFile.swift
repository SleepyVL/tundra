import Foundation

struct SettingsFile
{
    static let standardPath = "/Library/Application Support/Tundra/settings.json"
    static let largestFile = 64 * 1024

    enum Loaded: Equatable
    {
        case missing
        case damaged
        case found(TundraSettings)
    }

    private struct Contents: Codable
    {
        var version = 1
        var settings: TundraSettings
    }

    let path: String

    func load(for mac: MacAbilities) -> Loaded
    {
        guard FileManager.default.fileExists(atPath: path) else
        {
            return .missing
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        guard attributes?[.type] as? FileAttributeType == .typeRegular,
              let size = attributes?[.size] as? Int, size <= Self.largestFile,
              let data = FileManager.default.contents(atPath: path),
              let contents = try? JSONDecoder().decode(Contents.self, from: data), contents.version == 1,
              let settings = try? contents.settings.fitted(to: mac) else
        {
            return .damaged
        }
        return .found(settings)
    }

    func save(_ settings: TundraSettings) throws
    {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Contents(settings: settings)).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
    }
}
