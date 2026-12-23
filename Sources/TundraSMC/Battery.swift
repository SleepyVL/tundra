import Foundation
import IOKit

enum Battery
{
    static func isPresent(waitingUpTo seconds: TimeInterval = 0) -> Bool
    {
        var left = seconds
        while !isInstalled
        {
            guard left > 0 else
            {
                return false
            }
            usleep(250_000)
            left -= 0.25
        }
        return true
    }

    private static var isInstalled: Bool
    {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else
        {
            return false
        }
        defer
        {
            IOObjectRelease(service)
        }
        let installed = IORegistryEntryCreateCFProperty(service, "BatteryInstalled" as CFString, kCFAllocatorDefault, 0)
        return installed?.takeRetainedValue() as? Bool ?? true
    }
}
