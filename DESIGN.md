# Tundra

A fan control app for MacBooks. Swift, SwiftUI, no third-party packages, no tracking. The app
asks GitHub about new versions and nothing else, the helper has no network at all.
Runs on macOS 12 and newer, on Intel and Apple silicon.

## What is known about the hardware

AppleSMC user client, selector 2, 80-byte struct. Commands: 5 read, 6 write, 8 key by index, 9 key info. Both the
kernel return and the SMC result byte must be 0. Result 0x82 means refused for now, 0x84 means no such key.
Reading needs no privileges. Writing needs root.

`FNum` says how many fans there are. `F0Ac` real rpm, `F0Tg` target, `F0Mn` / `F0Mx` Apple's limits. The limits are
always read, never written down in the code.

| MacBook | Speeds | Manual switch | Source |
|---|---|---|---|
| Intel before 2018 (no T2) | `fpe2`, big endian, divided by 4 | `FS! `, `ui16` big endian, bit 0 is fan 0 | public reports |
| Intel 2018 to 2020 (T2) | `flt `, little endian | `F0Md`, `ui8 ` | measured, MacBookPro16,1 |
| M1, M2 | `flt ` | `F0Md`, written directly | public research, M2 unconfirmed |
| M3, M4 | `flt ` | `F0Md`, refused with 0x82 until `Ftst` is 1, then accepted within about 3 to 7 seconds | public research |
| M5 | `flt ` | `F0md`, lower case m, no `Ftst` | measured, Mac17,9 |
| no fan | | `FNum` is 0 or missing | |

None of this is chosen by model name. The helper looks at which keys exist and what type they are.

- Mode 0 is automatic, 1 is manual, 3 is macOS holding the fan on Apple silicon. Only 1 means manual.
- While `Ftst` is 1, macOS is partly kept away from the fans, even from one in mode 0. So on those Macs either every
  fan is Tundra's or none is, and `Ftst` goes back to 0 whenever none is.
- Sleep can clear `Ftst` and the mode.
- Another fan app running at the same time writes its own target back within seconds.
- Apple silicon normally works at higher temperatures than Intel, and macOS lets its fans stop completely.
- Temperatures are `sp78` (big endian, signed, divided by 256) or `flt `. Readings at or below 0 or above 125 are not
  real and are ignored.

Real key lists: `docs/smc-keys-macbookpro16-1.txt` (Intel) and `docs/smc-keys-mac17-9.txt` (M5 Pro).

## Going past Apple's limit

Only offered on a Mac where it has been measured. The list holds a model name and the highest speed tried:
MacBookPro16,1 at 7,500 rpm, where Apple's limits are 5,616 and 5,200. Everywhere else Apple's own limit is the ceiling
and the mode is not shown.

## Parts

1. **TundraCore**: settings, the fan curve, the safety rules, the message format. No IOKit and no clock.
2. **TundraSMC**: the SMC itself behind a small key-level protocol, the code that works out which kind of Mac this is,
   and pretend Macs of every kind above that behave the way the real firmware does.
3. **tundra-helper** (root daemon, `uk.stewart.tundra.helper`): owns the control loop. Works with the app closed.
4. **Tundra** (app): menu bar item with a panel, and a main window. Sets fans through the helper only. On a Mac the helper
   could never control, such as a MacBook without a fan or a desktop, it reads the temperatures and speeds itself and never
   asks for the helper.

## Sensors

"Hottest core" exists on every Mac and is what a new curve follows. It is the highest of `TCMX`, where there is one, and the
processor core sensors. If more than half of the core sensors give an error, whether of all of them or of those that once worked, it counts as unreadable. A core
that reads 0 is only asleep. On an M5 Pro there is also `TCMb`, which runs about 6 C above the hottest core sensor. Nobody
has published what it measures, so it is not used, and the marks in rule 7 are meant for the core sensors. Core sensors are `TC1C` to `TC8C` (and `TC0C`) on Intel, and everything starting `Tp`, `Te`
or `Tf` on Apple silicon.

The Intel list with its names is fixed. On Apple silicon the keys differ with every chip, so they are found when the
helper starts. If the list cannot be read whole, the helper gives the fans back, stops and starts again. They are sorted into groups by their first letters, and numbered as "Core sensor 12", because there are more sensors
than cores. Groups nobody can name for certain are left out. "Hottest graphics sensor" is the highest of the graphics ones.
A sensor's id never lets the app name an SMC key that was not found this way.

## Modes

- **Automatic**: macOS decides. Given back once, then left alone, so another fan app can be used.
- **Full blast**: each fan at its own Apple limit.
- **Beyond Apple's limit**: only where measured, see above.
- **Custom**: per fan, a fixed rpm, or a curve on one chosen sensor. The start temperature gives that fan's minimum, the full
  temperature gives its Apple limit, with a straight line between. Curves ease down slowly so the fans do not hunt.

## Safety rules, all in the helper

1. Two separate questions. **May it set the fans?** Only as root, only on a Mac with a battery, and only if every fan has
   believable limits (a maximum of 2,000 to 12,000 rpm, above a minimum over 0) and a manual switch it knows. Otherwise it is
   read-only and says why. Limits that look wrong are read again a few times first. **May it give a fan back?** As root, always,
   for any fan whose switch it knows, whatever the limits, the battery or the other fans look like.
2. It never accepts raw SMC keys or values from the app, only a settings message. Every number is checked for being
   finite, then limited: never under the fan's minimum, never over the ceiling for this Mac. A maximum that suddenly reads
   lower than at the start is ignored until it has read the same 3 times.
3. On start it first gives the fans back to macOS, `Ftst` included, before anything that can fail or refuse, then applies the
   saved settings.
4. On SIGTERM, SIGINT, or any error it cannot recover from, it gives the fans back before leaving. launchd restarts it if
   it dies, and rule 3 then clears up.
5. Giving back means: write mode 0 to every fan Tundra took and every fan that reads manual or cannot be read, and only when none
   reads manual, write `Ftst` 0. An `Ftst` that cannot be read counts as 1. A fan found manual while `Ftst` is 0 may refuse mode 0, then
   `Ftst` goes to 1 first until the fan lets go. If time runs out, `Ftst` is written 0 anyway as the last act. When stopping or
   before sleep this may take up to 10 seconds on a Mac with `Ftst` and 3 on others. It is never called done on the strength
   of a write alone, only on what reads back.
6. If a curve's sensor cannot be read for 3 rounds, or a write fails for 3, that fan goes back to macOS and the app is told
   why. A write that is accepted but does not read back the next round is a failure too: after 15 rounds in a row of that, the fan
   goes back. On a Mac with `Ftst` every fan goes back together. Waiting for macOS to let go is not a failed write, but after 15
   seconds of it Tundra gives up in the same way.
7. If the hottest core stays at the hot mark for 5 s, every fan gets at least Apple's limit until it has been under the cool
   mark for 30 s. The 5 s start again only after 5 s under the hot mark, so short dips do not hide the heat. Intel: 95 C and
   85 C. Apple silicon: 100 C and 90 C. Only raises, never lowers. Not in Automatic.
8. Before sleep it gives the fans back to macOS, after waking it applies the settings again. A sleep that was called off before
   Tundra gave the fans back changes nothing.
9. If another program keeps changing the target back (3 times in 10 s), the app says so, by name if it is a known fan app. If a
   known one never stops, rule 6 ends it, and then Tundra gives the fans back once and leaves them alone until a mode is chosen.
10. It loops once a second and writes only when the target or mode read back differs from what is wanted.

## New versions

Only the app looks, never the helper. What decides is in `Sources/TundraCore/Updates`, pure and without a clock, and is not
compiled into the helper.

- **The question.** One GET to `api.github.com/repos/SleepyVL/tundra/releases/latest`. No cookies, nothing kept on disk, user
  agent `Tundra`, a fixed language instead of the user's, 15 seconds at most, 1 MB at most, redirects only to `github.com` and
  `api.github.com`.
- **When.** 30 seconds after launch, then a day after the last answer, which is remembered across restarts. A timer looks at
  the wall clock at least every 15 minutes awake, so sleep and a changed clock need nothing special. A last check in the
  future counts as due. Failures are tried again after 10 minutes, then twice as long each time up to 6 hours, silently.
- **What counts.** A tag of 1 to 4 plain numbers with or without a `v`, compared as numbers, newer than this app, not a draft
  or a pre-release. 404 means nothing is published. Both links must be https on `github.com` under
  `/SleepyVL/tundra/releases/`, or the release is ignored. The first `.zip` is preferred, then the release page.
- **What is shown.** Only the version, written again from its numbers. No other text from the answer reaches the screen, and
  nothing from it is ever run. Links go to the default browser. Tundra never replaces itself.
- **Asking.** Once per version, in a panel that does not activate the app or take the keyboard. Checks by hand are answered in
  Settings, and the panel then comes forward. Not Now, or closing the panel, leaves the notice. Skip hides it until something
  newer than the skipped version.
- **The helper has its own version**, `helperVersion` in `Version.swift`. Raise it whenever anything the helper is built from
  changes in a way that matters: `Sources/Helper`, `Sources/TundraSMC` or `Sources/TundraCore` outside `Updates`. The app asks
  people to install the helper again only when that number differs.
- **Downloaded copies** carry `com.apple.quarantine`. `cp` would hand that mark to the installed helper, which is not
  notarised, and launchd has nobody to ask. So `install.sh` writes the helper's contents into a new file and checks its
  signature there, and is started through `bash`.
- `Tools/privacycheck.sh` runs in every build. The helper may hold no internet call and no web address. The app may use
  URLSession and hold exactly the one address above.
- `--pretend-update 9.9` (or `none`, or `offline`) shows all this without the network and saves nothing.

Versions before 1.2 do not look, so they cannot tell anyone.

## Talking to each other

Unix socket `/var/run/uk.stewart.tundra.sock`, owned by the uid given at install, mode 0600, peer checked with
`getpeereid` (that uid or root). One JSON object a line, versioned, bad input answered with an error and never a crash,
several clients at once, a slow or silent client never holds up the control loop.
Requests: `status`, `set` (whole settings object). The status carries what this Mac can do, fans, sensors with their names,
settings, active warnings and helper version. A newer app still understands an older helper well enough to ask for an update.

Settings are saved in `/Library/Application Support/Tundra/settings.json` (root, 0644, atomic write). Damaged or missing
means Automatic. Settings saved by version 1.0 still load. If they hold a different number of fans than this Mac has, the
fans that fit are kept. If a curve follows a sensor this Mac does not have, Tundra starts in Automatic and says so.
