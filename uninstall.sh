#!/bin/bash

set -euo pipefail
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

LABEL="uk.stewart.tundra.helper"
HELPER="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
SUPPORT="/Library/Application Support/Tundra"
SOCKET="/var/run/uk.stewart.tundra.sock"

if [ "$(id -u)" -ne 0 ]; then
    echo "This needs an administrator. Run it again with sudo in front." >&2
    exit 1
fi

if launchctl print "system/$LABEL" >/dev/null 2>&1; then
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    for _ in $(seq 1 60); do
        launchctl print "system/$LABEL" >/dev/null 2>&1 || break
        sleep 0.5
    done
    if launchctl print "system/$LABEL" >/dev/null 2>&1; then
        echo "The helper would not stop, so nothing was removed. Restart the Mac and try again." >&2
        exit 1
    fi
fi

if [ -x "$HELPER" ] && ! "$HELPER" --give-back; then
    echo "Restart the Mac if the fans do not settle down." >&2
fi

rm -f "$PLIST" "$HELPER" "$SOCKET" "$SUPPORT/settings.json"
rmdir "$SUPPORT" 2>/dev/null || true
echo "Tundra's helper is gone."
