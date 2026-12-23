import Darwin
import Foundation

enum OtherFanApps
{
    static let macsFanControl = "Macs Fan Control"

    static func running() -> String?
    {
        isRunning(macsFanControl) ? macsFanControl : nil
    }

    static func isRunning(_ name: String) -> Bool
    {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(Int(max(count, 0))).contains
        { pid in
            var letters = [UInt8](repeating: 0, count: 256)
            let length = proc_name(pid, &letters, UInt32(letters.count))
            return length > 0 && String(decoding: letters.prefix(Int(length)), as: UTF8.self) == name
        }
    }
}
