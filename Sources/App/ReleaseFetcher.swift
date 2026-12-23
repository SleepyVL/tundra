import Foundation

final class ReleaseFetcher: NSObject, URLSessionTaskDelegate, Sendable
{
    private let address: URL
    private let current: ReleaseVersion

    init(address: URL = ReleaseSite.latest, current: ReleaseVersion)
    {
        self.address = address
        self.current = current
    }

    func fetch() async -> UpdateAnswer
    {
        let session = URLSession(configuration: Self.configuration)
        defer
        {
            session.invalidateAndCancel()
        }
        guard let (bytes, response) = try? await session.bytes(from: address, delegate: self),
              let status = (response as? HTTPURLResponse)?.statusCode, response.expectedContentLength <= ReleaseSite.longestAnswer else
        {
            return .unreachable
        }
        var body = Data()
        do
        {
            for try await byte in bytes
            {
                body.append(byte)
                if body.count > ReleaseSite.longestAnswer
                {
                    return .unreachable
                }
            }
        }
        catch
        {
            return .unreachable
        }
        return UpdateAnswer(status: status, body: body, current: current)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest?
    {
        request.url.map(ReleaseSite.mayFollow) == true ? request : nil
    }

    private static var configuration: URLSessionConfiguration
    {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "Tundra", "Accept": "application/vnd.github+json", "Accept-Language": "en"]
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        return configuration
    }
}
