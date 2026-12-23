import Darwin
import Foundation

final class SocketServer: @unchecked Sendable
{
    static let mostClients = 24
    static let longestQueue: Int32 = 128
    static let mostWaiting = 256 * 1024
    static let silentFor: TimeInterval = 60

    private struct Client
    {
        var descriptor: Int32
        var incoming = LineBuffer()
        var outgoing = Data()
        var isLeaving = false
        var lastHeard = Date()
    }

    private let path: String
    private let owner: uid_t
    private let answer: (Data) -> Data
    private var listener: Int32 = -1
    private var clients: [Client] = []

    init(path: String, owner: uid_t, answer: @escaping (Data) -> Data)
    {
        self.path = path
        self.owner = owner
        self.answer = answer
    }

    func open() throws
    {
        try clearOldSocket()
        listener = try UnixSocket.open()
        let oldMask = umask(0o177)
        let result = try UnixSocket.withAddress(path) { bind(listener, $0, $1) }
        let code = errno
        umask(oldMask)
        guard result == 0 else
        {
            throw UnixSocket.Problem(step: "Could not make \(path)", code: code)
        }
        guard chown(path, owner, gid_t.max) == 0, chmod(path, 0o600) == 0, listen(listener, Self.longestQueue) == 0 else
        {
            throw UnixSocket.Problem(step: "Could not set up \(path)", code: errno)
        }
    }

    private func clearOldSocket() throws
    {
        var details = stat()
        guard lstat(path, &details) == 0 else
        {
            return
        }
        guard details.st_mode & S_IFMT == S_IFSOCK else
        {
            throw UnixSocket.Problem(step: "\(path) is not a socket", code: EEXIST)
        }
        let probe = try UnixSocket.open()
        defer
        {
            close(probe)
        }
        if try UnixSocket.withAddress(path, { connect(probe, $0, $1) }) == 0
        {
            throw UnixSocket.Problem(step: "Another helper is using \(path)", code: EADDRINUSE)
        }
        unlink(path)
    }

    func removeSocket()
    {
        unlink(path)
    }

    func run()
    {
        while true
        {
            var watched = [pollfd(fd: listener, events: Int16(POLLIN), revents: 0)]
            watched += clients.map
            { client in
                let events = (client.isLeaving ? 0 : POLLIN) | (client.outgoing.isEmpty ? 0 : POLLOUT)
                return pollfd(fd: client.descriptor, events: Int16(events), revents: 0)
            }
            let ready = poll(&watched, nfds_t(watched.count), 1000)
            if ready < 0 && errno != EINTR
            {
                return
            }
            if watched[0].revents & Int16(POLLERR | POLLNVAL | POLLHUP) != 0
            {
                return
            }

            for index in clients.indices where ready > 0
            {
                let events = Int32(watched[index + 1].revents)
                if events & (POLLIN | POLLHUP | POLLERR) != 0 && !clients[index].isLeaving
                {
                    receive(index)
                }
                if !clients[index].outgoing.isEmpty
                {
                    send(index)
                }
                else if events & (POLLHUP | POLLERR) != 0
                {
                    clients[index].isLeaving = true
                }
            }
            closeFinished()
            if ready > 0 && watched[0].revents & Int16(POLLIN) != 0
            {
                acceptNew()
            }
        }
    }

    private func acceptNew()
    {
        while true
        {
            let descriptor = accept(listener, nil, nil)
            guard descriptor >= 0 else
            {
                if errno != EWOULDBLOCK && errno != EINTR && errno != ECONNABORTED
                {
                    usleep(100_000)
                }
                return
            }
            var user = uid_t.max
            var group = gid_t.max
            guard getpeereid(descriptor, &user, &group) == 0, user == owner || user == 0 else
            {
                close(descriptor)
                continue
            }
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            UnixSocket.prepare(descriptor)
            if clients.count >= Self.mostClients, let quietest = clients.indices.min(by: { clients[$0].lastHeard < clients[$1].lastHeard })
            {
                close(clients[quietest].descriptor)
                clients.remove(at: quietest)
            }
            clients.append(Client(descriptor: descriptor))
        }
    }

    private func receive(_ index: Int)
    {
        var bytes = [UInt8](repeating: 0, count: 16 * 1024)
        let count = read(clients[index].descriptor, &bytes, bytes.count)
        if count < 0
        {
            if errno != EWOULDBLOCK && errno != EINTR
            {
                drop(index)
            }
            return
        }
        if count == 0
        {
            clients[index].isLeaving = true
            return
        }

        clients[index].lastHeard = Date()
        do
        {
            for line in try clients[index].incoming.add(Data(bytes[0..<count]))
            {
                clients[index].outgoing.append(answer(line))
                if clients[index].outgoing.count > Self.mostWaiting
                {
                    drop(index)
                    return
                }
            }
        }
        catch
        {
            clients[index].outgoing.append(HelperService.encode(Reply(ok: false, error: "That line was longer than 16 KB.")))
            clients[index].isLeaving = true
        }
    }

    private func send(_ index: Int)
    {
        let sent = clients[index].outgoing.withUnsafeBytes { write(clients[index].descriptor, $0.baseAddress, $0.count) }
        if sent > 0
        {
            clients[index].outgoing = Data(clients[index].outgoing.dropFirst(sent))
        }
        else if sent < 0 && errno != EWOULDBLOCK && errno != EINTR
        {
            drop(index)
        }
    }

    private func drop(_ index: Int)
    {
        clients[index].outgoing = Data()
        clients[index].isLeaving = true
    }

    private func closeFinished()
    {
        let now = Date()
        clients.removeAll
        { client in
            let isFinished = client.isLeaving && client.outgoing.isEmpty
            let isSilent = now.timeIntervalSince(client.lastHeard) > Self.silentFor
            if isFinished || isSilent
            {
                close(client.descriptor)
            }
            return isFinished || isSilent
        }
    }
}
