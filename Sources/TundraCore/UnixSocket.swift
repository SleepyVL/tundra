import Darwin
import Foundation

enum UnixSocket
{
    struct Problem: Error
    {
        var step: String
        var code: Int32

        var text: String
        {
            "\(step): \(String(cString: strerror(code)))"
        }
    }

    static func open() throws -> Int32
    {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else
        {
            throw Problem(step: "Could not make a socket", code: errno)
        }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        prepare(descriptor)
        return descriptor
    }

    static func prepare(_ descriptor: Int32)
    {
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32
    {
        var address = sockaddr_un()
        let letters = Array(path.utf8)
        guard !letters.isEmpty, letters.count < MemoryLayout.size(ofValue: address.sun_path) else
        {
            throw Problem(step: "The socket path is too long", code: ENAMETOOLONG)
        }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: letters) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(size)
        return withUnsafePointer(to: &address)
        { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, size) }
        }
    }
}
