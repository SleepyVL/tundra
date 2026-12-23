import Darwin
import Foundation

enum HelperProblem: Error, Equatable
{
    case notInstalled
    case notRunning
    case notAllowed
    case silent
    case otherVersion
    case refused(String)

    var title: String
    {
        switch self
        {
        case .notInstalled:
            return "The helper is not installed"
        case .notRunning, .silent:
            return "The helper is not answering"
        case .notAllowed:
            return "The helper belongs to another user"
        case .otherVersion:
            return "The helper is a different version"
        case .refused:
            return "The helper said no"
        }
    }

    var advice: String
    {
        switch self
        {
        case .notInstalled:
            return "Tundra needs a small helper to read and set the fans. Until then macOS is in charge of them. Run this in Terminal:"
        case .notRunning, .silent:
            return "Tundra keeps trying. If it does not come back in a few seconds, run this in Terminal to install it again:"
        case .notAllowed:
            return "It was installed from a different account. To use it from this one, run this in Terminal:"
        case .otherVersion:
            return "The app and its helper do not match. Run this in Terminal to update it:"
        case .refused(let reason):
            return reason
        }
    }
}

extension HelperStatus
{
    var isFromOldHelper: Bool
    {
        helperVersion != Tundra.helperVersion
    }
}

struct HelperClient: Sendable
{
    var path = Wire.socketPath
    var helperPath = Tundra.helperPath
    var patience: TimeInterval = 2

    private static let longestAnswer = 256 * 1024
    private static let queue = DispatchQueue(label: "uk.stewart.tundra.client", qos: .userInitiated)

    var isStandard: Bool
    {
        path == Wire.socketPath
    }

    func send(_ request: Request) async -> Result<HelperStatus, HelperProblem>
    {
        await withCheckedContinuation
        { continuation in
            Self.queue.async
            {
                continuation.resume(returning: exchange(request))
            }
        }
    }

    func exchange(_ request: Request) -> Result<HelperStatus, HelperProblem>
    {
        do
        {
            let line = try Message.line(request)
            let answer = try talk(line)
            guard let reply = try? JSONDecoder().decode(Reply.self, from: answer), reply.version == Wire.version else
            {
                return .failure(.otherVersion)
            }
            if let status = reply.status, reply.ok
            {
                return .success(status)
            }
            return .failure(.refused(reply.error ?? "It gave no reason."))
        }
        catch
        {
            return .failure(error as? HelperProblem ?? .silent)
        }
    }

    private func talk(_ line: Data) throws -> Data
    {
        guard let descriptor = try? UnixSocket.open() else
        {
            throw HelperProblem.silent
        }
        defer
        {
            close(descriptor)
        }
        let result = (try? UnixSocket.withAddress(path) { connect(descriptor, $0, $1) }) ?? -1
        if result != 0 && errno != EINPROGRESS
        {
            throw problem(for: errno)
        }

        let deadline = Date(timeIntervalSinceNow: patience)
        var unsent = line
        while !unsent.isEmpty
        {
            try wait(descriptor, POLLOUT, until: deadline)
            let sent = unsent.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            if sent > 0
            {
                unsent = Data(unsent.dropFirst(sent))
            }
            else if errno != EWOULDBLOCK && errno != EINTR
            {
                throw problem(for: errno)
            }
        }

        var answer = Data()
        var bytes = [UInt8](repeating: 0, count: 16 * 1024)
        while answer.count < Self.longestAnswer
        {
            try wait(descriptor, POLLIN, until: deadline)
            let count = read(descriptor, &bytes, bytes.count)
            if count == 0
            {
                throw HelperProblem.silent
            }
            if count > 0
            {
                answer.append(contentsOf: bytes[0..<count])
                if answer.last == UInt8(ascii: "\n")
                {
                    return answer
                }
            }
            else if errno != EWOULDBLOCK && errno != EINTR
            {
                throw HelperProblem.silent
            }
        }
        throw HelperProblem.otherVersion
    }

    private func wait(_ descriptor: Int32, _ event: Int32, until deadline: Date) throws
    {
        let left = deadline.timeIntervalSinceNow
        var watched = pollfd(fd: descriptor, events: Int16(event), revents: 0)
        guard left > 0, poll(&watched, 1, Int32(left * 1000) + 1) != 0 else
        {
            throw HelperProblem.silent
        }
    }

    private func problem(for code: Int32) -> HelperProblem
    {
        if code == EACCES || code == EPERM
        {
            return .notAllowed
        }
        let isMissing = isStandard && !FileManager.default.fileExists(atPath: helperPath)
        return isMissing ? .notInstalled : .notRunning
    }
}
