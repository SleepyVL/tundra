import Foundation

struct LaunchOptions
{
    var socketPath = Wire.socketPath
    var openPanel = false
    var openPage: MainPage?

    init(_ arguments: [String], _ environment: [String: String])
    {
        if let path = environment["TUNDRA_SOCKET"], !path.isEmpty
        {
            socketPath = path
        }
        for (option, value) in zip(arguments, arguments.dropFirst())
        {
            if option == "--socket"
            {
                socketPath = value
            }
            else if option == "--open"
            {
                openPanel = value == "panel"
                openPage = MainPage(rawValue: value)
            }
        }
    }
}
