# Tundra

A fan control app for one machine: the 16-inch 2019 MacBook Pro (MacBookPro16,1, Intel i9-9980HK,
Radeon Pro 5500M, T2, macOS 26). Swift, SwiftUI, no third-party packages, no network, no tracking.

## What is known about this Mac (measured 22 Dec 2026)

- AppleSMC user client, selector 2, 80-byte struct. Commands: 5 read, 6 write, 8 key by index, 9 key info.
  Both the kernel return and the SMC result byte must be 0.
- Reading needs no privileges. Writing needs root.
- Two fans, 0 = left, 1 = right. `F0Ac` real rpm, `F0Tg` target, `F0Mn` / `F0Mx` Apple's limits, `F0Md` mode
  (0 = macOS decides, 1 = manual). All `flt ` little endian except `F0Md`, `ui8 `.
- Apple's limits: left 1836 to 5616, right 1700 to 5200. Read them, do not hard-code them.
- The fans go past `F0Mx` when asked: 7,500 was accepted and gave about 7,400 to 7,580 rpm on both. Nothing above
  7,500 was ever tried, so 7,500 is the ceiling.
- Another fan app running at the same time writes its own target back within seconds.
- Every sensor with a sample value: `docs/smc-keys-macbookpro16-1.txt`. `sp78` is big endian, signed, divided by 256.
  Readings at or below 0 or above 125 are not real and are ignored.

## Parts

1. **TundraCore** (library): the settings model, the fan curve, the safety rules, the message format. No IOKit, no
   clock of its own (time is passed in), so all of it can be tested.
2. **TundraSMC** (library): the SMC reader and writer behind a protocol, plus a simulated one with plausible fans
   (they take seconds to spin up) and temperatures.
3. **tundra-helper** (root daemon, `uk.stewart.tundra.helper`): owns the control loop. Works with the app closed.
4. **Tundra** (app): menu bar item with a panel, and a main window. Reads and sends through the helper only.

## Modes

- **Automatic**: mode 0 on both fans, macOS decides. Given back once, then left alone, so another fan app can be used.
- **Full blast**: each fan at its own Apple limit.
- **Beyond Apple's limit**: both fans at a chosen speed from Apple's limit to 7,500, default 7,500. Says plainly that it is louder and
  may wear the fans sooner. Not locked behind a timer.
- **Custom**: per fan, a fixed rpm, or a curve on one chosen sensor (start temperature = that fan's minimum, full temperature
  = that fan's Apple limit, straight line between). Curves ease down slowly (hysteresis) so the fans do not hunt.

## Safety rules, all in the helper

1. The helper refuses to write on any model but MacBookPro16,1. Elsewhere it runs read-only or simulated.
2. It never accepts raw SMC keys or values from the app, only a settings message. Every number is checked for being
   finite, then limited: never under the fan's minimum, never over 7,500.
3. On start it first gives the fans back to macOS, then applies the saved settings.
4. On SIGTERM, SIGINT, or any error it cannot recover from, it gives the fans back to macOS (mode 0) before leaving.
   launchd restarts it if it dies, and rule 3 then clears up.
5. If a curve's sensor cannot be read for 3 rounds, or a write fails for 3, that fan goes back to macOS and the app is told why.
6. If the hottest core (`TCMX`) is at 95 C or more for 5 s, both fans get at least Apple's limit until it is
   under 85 C for 30 s. Only raises, never lowers. Not in Automatic. The app shows when it is doing this.
7. Before sleep it gives the fans back to macOS; after waking it applies the settings again.
8. If another program keeps changing the target back (3 times in 10 s), the app says so by name if Macs Fan Control is running.
9. It loops once a second and writes only when the target or mode read back differs from what is wanted.

## Talking to each other

Unix socket `/var/run/uk.stewart.tundra.sock`, owned by the uid given at install, mode 0600, peer checked with
`getpeereid` (that uid or root). One JSON object a line, versioned, 16 KB a line at most, bad input answered with an error and never a
crash, several clients at once, a slow or silent client never holds up the control loop.
Requests: `status`, `set` (whole settings object). The status carries fans, sensors, settings, active warnings and helper version.

Settings are saved in `/Library/Application Support/Tundra/settings.json` (root, 0644, atomic write). Damaged or missing means Automatic.
