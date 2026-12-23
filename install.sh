#!/bin/bash

set -euo pipefail
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
umask 022

LABEL="uk.stewart.tundra.helper"
HELPER="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
SUPPORT="/Library/Application Support/Tundra"
SOCKET="/var/run/uk.stewart.tundra.sock"

stop()
{
    echo "$1" >&2
    exit 1
}

[ "$(id -u)" -eq 0 ] || stop "This needs an administrator. Run it again with sudo in front."
ALLOWED="${SUDO_UID:-}"
[[ "$ALLOWED" =~ ^[1-9][0-9]{0,8}$ ]] && [ "$ALLOWED" -ge 500 ] && id -un "$ALLOWED" >/dev/null 2>&1 \
    || stop "Run this with sudo from your own account, so the helper knows who may use it. Nothing was changed."
if pgrep -x "Macs Fan Control" >/dev/null; then
    stop "Macs Fan Control is running, and two fan apps would fight. Quit it, then run this again. Nothing was changed."
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SOURCE=""
for candidate in "$HERE/../Helpers/tundra-helper" "$HERE/build/Tundra.app/Contents/Helpers/tundra-helper"; do
    if [ -f "$candidate" ] && [ ! -L "$candidate" ]; then
        SOURCE="$candidate"
        break
    fi
done
[ -n "$SOURCE" ] || stop "The helper is not here. Run the copy of this script inside Tundra.app, or build Tundra first with ./build.sh. Nothing was changed."

mkdir -p "/Library/PrivilegedHelperTools"
NEW_HELPER="$(mktemp "/Library/PrivilegedHelperTools/.$LABEL.XXXXXX")"
NEW_PLIST="$(mktemp "/Library/LaunchDaemons/.$LABEL.XXXXXX")"
trap 'rm -f "$NEW_HELPER" "$NEW_PLIST"' EXIT
cat "$SOURCE" > "$NEW_HELPER"
chown root:wheel "$NEW_HELPER"
chmod 755 "$NEW_HELPER"
codesign --verify --strict "$NEW_HELPER" 2>/dev/null || stop "The helper is damaged. Download or build Tundra again. Nothing was changed."
VERSION="$("$NEW_HELPER" --version)" || stop "The helper does not run on this Mac. Tundra needs macOS 12 or newer. Nothing was changed."

RESULT=0
REASON="$("$NEW_HELPER" --check 2>/dev/null)" || RESULT=$?
if [ "$RESULT" -eq 1 ] && [[ "$REASON" == *"has no fan"* ]]; then
    stop "This Mac has no fan, so it needs no helper. Tundra shows its temperatures without one. Nothing was changed."
elif [ "$RESULT" -eq 1 ] && [ -n "$REASON" ]; then
    stop "$REASON The helper was not installed. Nothing was changed."
elif [ "$RESULT" -ne 0 ]; then
    stop "The helper could not look at the fans. Download or build Tundra again. Nothing was changed."
fi

cat > "$NEW_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$HELPER</string>
        <string>--allow-uid</string>
        <string>$ALLOWED</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
plutil -lint "$NEW_PLIST" >/dev/null || stop "The launchd file came out wrong. Nothing was changed."
chown root:wheel "$NEW_PLIST"
chmod 644 "$NEW_PLIST"

if launchctl print "system/$LABEL" >/dev/null 2>&1; then
    echo "Stopping the old helper"
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    for _ in $(seq 1 60); do
        launchctl print "system/$LABEL" >/dev/null 2>&1 || break
        sleep 0.5
    done
    ! launchctl print "system/$LABEL" >/dev/null 2>&1 || stop "The old helper would not stop. Restart the Mac and try again."
fi

mv -f "$NEW_HELPER" "$HELPER"
mv -f "$NEW_PLIST" "$PLIST"
mkdir -p "$SUPPORT"
chown root:wheel "$SUPPORT"
chmod 755 "$SUPPORT"

launchctl enable "system/$LABEL"
STARTED=0
for _ in 1 2 3 4 5; do
    if launchctl bootstrap system "$PLIST" 2>/dev/null; then
        STARTED=1
        break
    fi
    sleep 1
done
[ "$STARTED" -eq 1 ] || stop "The helper is in place but launchd would not start it. On macOS 13 or newer, check that Tundra is allowed in System Settings, General, Login Items. Then run this again."

for _ in $(seq 1 20); do
    if [ -S "$SOCKET" ]; then
        echo "Tundra's helper $VERSION is installed and running, for $(id -un "$ALLOWED")."
        exit 0
    fi
    sleep 0.5
done
stop "The helper was started but is not answering. To see why:  log show --last 5m --predicate 'subsystem == \"$LABEL\"'"
