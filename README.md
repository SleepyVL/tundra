# Tundra

Fan control for MacBooks, Intel and Apple silicon, on macOS 12 or newer. It shows the fans and the temperature
sensors in the menu bar, and lets you pick how the fans behave.

No tracking and no account. The only thing Tundra uses the internet for is to ask GitHub once a day whether there is a
newer version, and you can switch that off. The helper, the part that runs as root, never goes online.

It changes how your Mac cools itself, so use it at your own risk.

## Which MacBooks

Tundra looks at how the fans of your Mac are switched, not at the model name, and leaves them alone if it does not know
the way. "Tested" below means on real fans.

| MacBook | Fan control | How far it has been tried |
|---|---|---|
| 16-inch 2019 | yes | **Tested.** All four modes, with version 1.1. |
| Other Intel, 2018 to 2020 | yes | Not tested. Made to work like the 16-inch 2019. |
| Intel before 2018 | yes | Not tested. From public reports and a pretend Mac. |
| M1 | yes | Not tested. From public research and a pretend Mac. |
| M2 | yes | Not tested. Expected to work like the M1, which nobody has confirmed. |
| M3, M4 | yes | Not tested. From public research and a pretend Mac. |
| M5 | yes | **Tested** on an M5 Pro with version 1.1: Automatic, Full blast and fixed speeds. |
| No fan, such as the MacBook Air with Apple silicon | nothing to control | Shows temperatures only. Tried with a pretend Mac. |

Also not tried on a real Mac yet: sleep and wake, a restart, and the heat protection with a processor that is really
that hot. The tests cover all three with pretend fans.

Tundra is built to run on macOS 12 to 15 but has not been tried there.

On M3 and M4 it can take a few seconds before macOS lets go of the fans. Tundra says so while it waits, and gives up
after 15 seconds.

On a desktop Mac, Tundra shows what it can read and never touches the fans.

## What each mode does

| Mode | What happens |
|---|---|
| **Automatic** | macOS decides, as if Tundra were not here. |
| **Full blast** | Each fan at the fastest speed Apple allows. |
| **Beyond Apple's limit** | Faster than Apple allows. Only on the 16-inch 2019, up to 7,500 rpm. |
| **Custom** | Each fan gets a fixed speed, or follows a temperature you choose. |

In Custom, a curve runs the fan at its slowest up to one temperature and at Apple's limit from another, with a
straight line between. It speeds up at once and slows down gently, so the fans do not keep changing their mind.

### About going past Apple's limit

This is only offered where it has been measured, and that is one Mac: the 16-inch 2019. Apple stops its fans at about
5,600 rpm left and 5,200 right. Both reached about 7,400 to 7,580 when asked for 7,500, and nothing faster has been
tried, so Tundra stops there. It is louder. It probably wears the fans out sooner, and nobody can say by how much. It
stays on until you choose something else. If a fan starts to rattle or grind, go back to Automatic.

On every other MacBook, Apple's own limit is the fastest Tundra goes.

## Build

You need Xcode, or Command Line Tools with the macOS 26 SDK or newer. The app it makes is for macOS 12 or newer.

```
./build.sh          makes build/Tundra.app
./build.sh --test   runs the tests
```

`Tools/release.sh` runs the tests, builds, checks the signature and makes `build/Tundra-<version>.zip`. It publishes nothing.

Building never installs anything. To try Tundra on any Mac with pretend fans:

```
Tools/simulate.sh            the 16-inch 2019
Tools/simulate.sh m4         another kind of Mac
Tools/simulate.sh m4 --hot   the same, with a processor stuck too hot
Tools/simulate.sh m4 --update 9.9   as if Tundra 9.9 were out, without asking GitHub
Tools/simulate.sh --help     lists every kind
```

## Install

1. Quit Macs Fan Control if you use it. Two fan apps fight over the fans.
2. Get `Tundra.app`: unzip it from the [releases page](https://github.com/SleepyVL/tundra/releases), or build it as above.
3. Drag it into Applications before you open it.
4. Open Tundra. It lives in the menu bar. If you downloaded it, macOS stops it the first time, see below.
5. Install the helper, the small program that is allowed to set the fans:

   ```
   sudo bash /Applications/Tundra.app/Contents/Resources/install.sh
   ```

A MacBook with no fan needs no helper, so skip steps 1 and 5. If you run the script anyway, it says so and changes nothing.
It does the same on any Mac whose fans Tundra cannot control, and tells you why.

The helper does the work, so your mode carries on with the app closed and after a restart.

### Opening a downloaded copy the first time

Tundra is not signed with a paid Apple developer account, so Apple has not checked it and macOS will not open a downloaded
copy straight away. If you trust it:

1. Open Tundra. macOS says it cannot check it. Close that message, and do not move Tundra to the Bin.
2. Open System Settings, Privacy & Security, and scroll down to the line about Tundra.
3. Choose Open Anyway and confirm. On macOS 12 this is in System Preferences, Security & Privacy, General.

macOS will probably ask this again for each new version you download. A copy you built yourself opens without it.

The install command starts with `sudo bash` because macOS may refuse to run a downloaded script directly. The script puts
its own copy of the helper in place, without the mark macOS gives to downloads, because the helper has no window in which
macOS could ask you about it. Running the command is your permission for that.

## Update

A little after it starts, and then once a day, Tundra asks GitHub for the number of the newest version. If there is a newer
one, a small window asks once whether you want to download it:

- **Download** opens it in your browser. Tundra never replaces itself.
- **Not Now** closes the window. A line with a Download button stays in the panel and on the Fans page.
- **Skip This Version** keeps quiet until there is a newer one.

Settings has the switch, the time of the last check and a Check Now button. With the switch off, Tundra only asks when you
press that button or choose Check for Updates in the Tundra menu.

The question holds nothing about you, your Mac or the version you have. As with every website, GitHub does see the internet
address it came from.

To put the new version in place:

1. Quit Tundra. The helper keeps your fan mode going.
2. Replace the app in Applications with the new one and open it, as above.
3. If Tundra says the helper is old, run the command it shows. Most updates do not need this. Your settings are kept.

Versions before 1.2 cannot tell you about new ones. If you have one of those, look at the
[releases page](https://github.com/SleepyVL/tundra/releases) yourself this once.

## Remove

```
sudo bash /Applications/Tundra.app/Contents/Resources/uninstall.sh
```

This gives the fans back to macOS and removes the helper and its settings. Then drag Tundra to the Bin.

## How it stays safe

- The helper only writes on a MacBook whose fans it knows how to switch, with limits that make sense. On any other Mac
  it can look but not touch.
- No fan goes below its own minimum or above Apple's limit, whatever the app asks for. The one exception is the
  16-inch 2019, where the most is 7,500 rpm.
- If the hottest core stays too hot for 5 seconds, every fan goes to at least Apple's limit until it has been cool for
  30 seconds. Too hot is 95 °C on Intel and 100 °C on Apple silicon, cool is under 85 °C and under 90 °C. This works
  in every mode but Automatic, where macOS is in charge anyway.
- The fans go back to macOS when the helper stops, before sleep, and when a sensor or fan stops responding.
- If another program keeps changing the fans, Tundra says so.

## Where things are

| Folder | What is in it |
|---|---|
| `Sources/TundraCore` | Settings, the fan curve, the safety rules and the messages. No hardware, no clock. `Updates` in it is for the app only. |
| `Sources/TundraSMC` | Reads and sets the real fans, and the pretend Macs. |
| `Sources/Helper` | The program that runs as root and owns the control loop. |
| `Sources/App` | The menu bar item, its panel and the window. |
| `Tests` | Run by `./build.sh --test`. |

`DESIGN.md` has the full rules.

## Thanks

What Tundra knows about setting the fans on M1 to M5 comes from the research in
[macos-smc-fan](https://github.com/agoodkind/macos-smc-fan).

## Licence

MIT, see [LICENSE](LICENSE).
