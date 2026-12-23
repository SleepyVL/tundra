import Foundation

struct HelperOptions: Equatable
{
    struct Problem: Error, Equatable
    {
        var text: String
    }

    static let usage = """
    Usage: tundra-helper [options]
      --allow-uid <number>   the user allowed to use the socket, as well as root
      --socket <path>        where to put the socket
      --settings <path>      where the settings are kept
      --simulate             pretend fans, needs --socket and --settings
      --simulate-mac <name>  with --simulate, which Mac to pretend to be:
                             \(PretendMac.allCases.map(\.rawValue).joined(separator: ", "))
      --simulate-heat        with --simulate, a processor stuck 2 degrees above the hot mark
      --state <path>         with --simulate, writes what the pretend fans are doing to this file
      --check                say whether the fans of this Mac can be controlled, and change nothing (needs root)
      --give-back            give the fans back to macOS, then leave (needs root)
      --version              print the version
    """

    var simulate = false
    var simulateHeat = false
    var simulatedMac = PretendMac.intel
    var check = false
    var giveBack = false
    var showVersion = false
    var showHelp = false
    var allowedUser: uid_t?
    var socketPath = Wire.socketPath
    var settingsPath = SettingsFile.standardPath
    var statePath: String?

    init(_ arguments: [String]) throws
    {
        var given: Set<String> = []
        var rest = arguments[...]
        while let option = rest.popFirst()
        {
            given.insert(option)
            switch option
            {
            case "--simulate":
                simulate = true
            case "--simulate-heat":
                simulateHeat = true
            case "--simulate-mac":
                let name = try Self.value(of: option, from: &rest)
                guard let mac = PretendMac(rawValue: name) else
                {
                    throw Problem(text: "There is no pretend Mac called \(name).")
                }
                simulatedMac = mac
            case "--check":
                check = true
            case "--give-back":
                giveBack = true
            case "--version":
                showVersion = true
            case "--help", "-h":
                showHelp = true
            case "--socket":
                socketPath = try Self.value(of: option, from: &rest)
            case "--settings":
                settingsPath = try Self.value(of: option, from: &rest)
            case "--state":
                statePath = try Self.value(of: option, from: &rest)
            case "--allow-uid":
                guard let user = uid_t(try Self.value(of: option, from: &rest)), user != 0, user != uid_t.max else
                {
                    throw Problem(text: "--allow-uid needs the number of a normal user.")
                }
                allowedUser = user
            default:
                throw Problem(text: "Unknown option: \(option)")
            }
        }

        if simulate && !check && !(given.contains("--socket") && given.contains("--settings"))
        {
            throw Problem(text: "--simulate needs --socket and --settings.")
        }
        if !simulate && (statePath != nil || simulateHeat || given.contains("--simulate-mac"))
        {
            throw Problem(text: "--state, --simulate-heat and --simulate-mac only work with --simulate.")
        }
        if check && giveBack
        {
            throw Problem(text: "--check changes nothing, so it does not go with --give-back.")
        }
        if simulate && giveBack
        {
            throw Problem(text: "--give-back is for the real fans, leave out --simulate.")
        }
    }

    private static func value(of option: String, from rest: inout ArraySlice<String>) throws -> String
    {
        guard let value = rest.popFirst(), !value.isEmpty, !value.hasPrefix("--") else
        {
            throw Problem(text: "\(option) needs a value.")
        }
        return value
    }
}
