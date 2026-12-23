import Foundation

@MainActor
func appTests()
{
    test("app: temperatures in both units, and a dash when there is none")
    {
        expectEqual(TemperatureUnit.celsius.text(61.4), "61°")
        expectEqual(TemperatureUnit.fahrenheit.text(61.4), "143°")
        expectEqual(TemperatureUnit.celsius.text(nil), "--")
        expectEqual(TemperatureUnit.celsius.spoken(61.4), "61 degrees Celsius")
    }

    test("app: the menu bar shows what was chosen")
    {
        let bench = Bench(core: 72)
        bench.round()
        let status = bench.controller.status()
        let speed = Format.speed(bench.fans.fans.map(\.speed).max()!.rounded())
        expectEqual(MenuBarContent.both.text(for: status, unit: .celsius), "72°  \(speed)")
        expectEqual(MenuBarContent.temperature.text(for: status, unit: .celsius), "72°")
        expectEqual(MenuBarContent.speed.text(for: status, unit: .celsius), speed)
        expectEqual(MenuBarContent.iconOnly.text(for: status, unit: .celsius), "")
        expectEqual(MenuBarContent.both.text(for: nil, unit: .celsius), "")
    }

    test("app: speeds and shares never go outside the bar")
    {
        expectEqual(Format.speed(7412), "7,412 rpm")
        expectEqual(Format.speed(nil), "-- rpm")
        expectEqual(Format.share(5616, from: 1836, to: 5616), 1)
        expectEqual(Format.share(9000, from: 1836, to: 5616), 1)
        expectEqual(Format.share(0, from: 1836, to: 5616), 0)
        expectEqual(Format.share(5, from: 5, to: 5), 0)
        expectEqual(Format.share(.nan, from: 1, to: 5), 0)
    }

    test("app: the install command survives any folder name")
    {
        expectEqual(Format.installCommand(bundlePath: "/Applications/Tundra.app"),
                    "sudo bash '/Applications/Tundra.app/Contents/Resources/install.sh'")
        expectEqual(Format.installCommand(bundlePath: "/Users/a/It's $HOME/Tundra.app"),
                    "sudo bash '/Users/a/It'\\''s $HOME/Tundra.app/Contents/Resources/install.sh'")
    }

    test("app: a missing helper and a missing socket are told apart, without waiting")
    {
        let started = Date()
        var client = HelperClient(path: "/tmp/tundra-nothing-here.sock")
        expectEqual(client.exchange(Request(request: .status)), .failure(.notRunning))
        client.path = Wire.socketPath
        client.helperPath = "/tmp/tundra-no-helper"
        if !FileManager.default.fileExists(atPath: Wire.socketPath)
        {
            expectEqual(client.exchange(Request(request: .status)), .failure(.notInstalled))
        }
        expect(Date().timeIntervalSince(started) < 0.5)
    }
}
