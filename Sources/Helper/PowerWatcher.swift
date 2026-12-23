import Foundation
import IOKit
import IOKit.pwr_mgt

final class PowerWatcher
{
    private enum Event
    {
        static let maySleep: UInt32 = 0xE000_0270
        static let willSleep: UInt32 = 0xE000_0280
        static let willNotSleep: UInt32 = 0xE000_0290
        static let hasWoken: UInt32 = 0xE000_0300
    }

    private let service: HelperService
    private var rootPort: io_connect_t = 0
    private var notifier: io_object_t = 0
    private var port: IONotificationPortRef?

    init(service: HelperService)
    {
        self.service = service
    }

    func start() -> Bool
    {
        let me = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(me, &port,
        { context, _, event, argument in
            guard let context else
            {
                return
            }
            Unmanaged<PowerWatcher>.fromOpaque(context).takeUnretainedValue().handle(event, argument)
        }, &notifier)
        guard rootPort != 0, let port else
        {
            return false
        }
        IONotificationPortSetDispatchQueue(port, service.control)
        return true
    }

    private func handle(_ event: UInt32, _ argument: UnsafeMutableRawPointer?)
    {
        switch event
        {
        case Event.maySleep:
            allow(argument)
        case Event.willSleep:
            service.prepareForSleep()
            allow(argument)
        case Event.willNotSleep, Event.hasWoken:
            service.wake()
        default:
            break
        }
    }

    private func allow(_ argument: UnsafeMutableRawPointer?)
    {
        IOAllowPowerChange(rootPort, Int(bitPattern: argument))
    }
}
