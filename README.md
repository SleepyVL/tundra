# Tundra

Fan control for one Mac: the 16-inch 2019 MacBook Pro (MacBookPro16,1) on macOS 26. It shows both fans and
every temperature sensor in the menu bar, and lets you pick how the fans behave.

No tracking, no account, no internet connection.

## Status

Version 1.0. All four modes have been tried on the real fans of a 16-inch 2019 MacBook Pro.

Not tried on the real Mac yet: sleep and wake, a restart, and the heat protection with the processor really at 95 °C.
All three are covered by the tests with pretend fans.

It changes how your Mac cools itself, so use it at your own risk.

## What each mode does

| Mode | What happens |
|---|---|
| **Automatic** | macOS decides, as if Tundra were not here. |
| **Full blast** | Each fan at the fastest speed Apple allows, about 5,600 rpm left and 5,200 right. |
| **Beyond Apple's limit** | Both fans faster than Apple allows, up to 7,500 rpm. |
| **Custom** | Each fan gets a fixed speed, or follows a temperature you choose. |

In Custom, a curve runs the fan at its slowest up to one temperature and at Apple's limit from another, with a
straight line between. It speeds up at once and slows down gently, so the fans do not keep changing their mind.

### About going past Apple's limit

Apple stops these fans well below what they can do. On the Mac this was made for, both reached about 7,400 to
7,580 rpm when asked for 7,500, and nothing faster has been tried, so Tundra stops there. It is louder. It
probably wears the fans out sooner, and nobody can say by how much. It stays on until you choose something else.
If a fan starts to rattle or grind, go back to Automatic.

## Build

You need Xcode, or Command Line Tools with the macOS 26 SDK or newer.

```
./build.sh          makes build/Tundra.app
./build.sh --test   runs the tests
```

Building never installs anything. To try Tundra on any Mac with pretend fans:

```
Tools/simulate.sh          ordinary temperatures
Tools/simulate.sh --hot    a processor stuck at 97 degrees
```

## Install

1. Quit Macs Fan Control if you use it. Two fan apps fight over the fans.
2. Drag `build/Tundra.app` into Applications.
3. Install the helper, the small program that is allowed to set the fans:

   ```
   sudo /Applications/Tundra.app/Contents/Resources/install.sh
   ```

4. Open Tundra. It lives in the menu bar.

To update, build again, replace the app and run the same command again.

The helper does the work, so your mode carries on with the app closed and after a restart.

## Remove

```
sudo /Applications/Tundra.app/Contents/Resources/uninstall.sh
```

This gives the fans back to macOS and removes the helper and its settings. Then drag Tundra to the Bin.

## How it stays safe

- The helper only ever writes to a MacBookPro16,1. On any other Mac it can look but not touch.
- No fan goes below its own minimum or above 7,500 rpm, whatever the app asks for.
- If the hottest core stays at 95 °C for 5 seconds, both fans go to at least Apple's limit until it has been under
  85 °C for 30 seconds. This works in every mode but Automatic, where macOS is in charge anyway.
- The fans go back to macOS when the helper stops, before sleep, and when a sensor or fan stops responding.
- If another program keeps changing the fans, Tundra says so.

## Where things are

| Folder | What is in it |
|---|---|
| `Sources/TundraCore` | Settings, the fan curve, the safety rules and the messages. No hardware, no clock. |
| `Sources/TundraSMC` | Reads and sets the real fans, and the pretend ones. |
| `Sources/Helper` | The program that runs as root and owns the control loop. |
| `Sources/App` | The menu bar item, its panel and the window. |
| `Tests` | Run by `./build.sh --test`. |

`DESIGN.md` has the full rules.
