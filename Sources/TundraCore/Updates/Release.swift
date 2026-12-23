import Foundation

struct ReleaseVersion: Codable, Comparable, Sendable
{
    static let mostParts = 4
    static let longestPart = 6

    let parts: [Int]

    init?(_ tag: String)
    {
        let numbers = tag.first == "v" || tag.first == "V" ? tag.dropFirst() : tag[...]
        let pieces = numbers.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= Self.mostParts, pieces.allSatisfy(Self.isNumber) else
        {
            return nil
        }
        parts = pieces.compactMap { Int($0) }
    }

    var text: String
    {
        parts.map(String.init).joined(separator: ".")
    }

    static func == (left: ReleaseVersion, right: ReleaseVersion) -> Bool
    {
        !(left < right) && !(right < left)
    }

    static func < (left: ReleaseVersion, right: ReleaseVersion) -> Bool
    {
        left.padded.lexicographicallyPrecedes(right.padded)
    }

    private var padded: [Int]
    {
        parts + Array(repeating: 0, count: max(Self.mostParts - parts.count, 0))
    }

    private static func isNumber(_ piece: Substring) -> Bool
    {
        (1...longestPart).contains(piece.count) && piece.allSatisfy { ("0"..."9").contains($0) } && (piece == "0" || piece.first != "0")
    }
}

struct Release: Codable, Equatable, Sendable
{
    let version: ReleaseVersion
    let page: URL
    let download: URL

    init?(version: ReleaseVersion, page: URL, download: URL)
    {
        guard ReleaseSite.isOurs(page), ReleaseSite.isOurs(download) else
        {
            return nil
        }
        self.version = version
        self.page = page
        self.download = download
    }

    var isTrusted: Bool
    {
        ReleaseSite.isOurs(page) && ReleaseSite.isOurs(download)
    }
}

enum ReleaseSite
{
    static let latest = URL(string: "https://api.github.com/repos/SleepyVL/tundra/releases/latest")!
    static let longestAnswer = 1024 * 1024

    private static let host = "github.com"
    private static let folder = "/SleepyVL/tundra/releases/"

    static func isOurs(_ link: URL) -> Bool
    {
        guard let parts = plainParts(of: link), parts.host == host, parts.query == nil, parts.fragment == nil else
        {
            return false
        }
        let climbs = parts.path.components(separatedBy: CharacterSet(charactersIn: "/\\")).contains { $0 == ".." || $0 == "." }
        return parts.path.hasPrefix(folder) && parts.path.count > folder.count && !climbs
    }

    static func mayFollow(_ link: URL) -> Bool
    {
        plainParts(of: link).map { $0.host == host || $0.host == latest.host } ?? false
    }

    static func page(for version: ReleaseVersion) -> URL?
    {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "\(folder)tag/v\(version.text)"
        return parts.url
    }

    private static func plainParts(of link: URL) -> URLComponents?
    {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: true), parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.port == nil else
        {
            return nil
        }
        return parts
    }
}

enum UpdateAnswer: Equatable, Sendable
{
    case newer(Release)
    case nothingNewer
    case unreachable

    init(status: Int, body: Data, current: ReleaseVersion)
    {
        if status == 404
        {
            self = .nothingNewer
            return
        }
        guard status == 200, body.count <= ReleaseSite.longestAnswer, let latest = try? JSONDecoder().decode(LatestRelease.self, from: body) else
        {
            self = .unreachable
            return
        }
        self = latest.release(newerThan: current).map(UpdateAnswer.newer) ?? .nothingNewer
    }
}

private struct LatestRelease: Decodable
{
    struct Asset: Decodable
    {
        var name: String
        var browser_download_url: String
    }

    var tag_name: String
    var html_url: String
    var draft: Bool?
    var prerelease: Bool?
    var assets: [Asset]?

    func release(newerThan current: ReleaseVersion) -> Release?
    {
        guard draft != true, prerelease != true, let version = ReleaseVersion(tag_name), version > current,
              let page = URL(string: html_url), ReleaseSite.isOurs(page) else
        {
            return nil
        }
        let archive = (assets ?? []).lazy.filter { $0.name.lowercased().hasSuffix(".zip") }
            .compactMap { URL(string: $0.browser_download_url) }.first(where: ReleaseSite.isOurs)
        return Release(version: version, page: page, download: archive ?? page)
    }
}
