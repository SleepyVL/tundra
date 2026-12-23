#!/bin/bash

set -euo pipefail

[ "$#" -eq 2 ] || { echo "usage: Tools/privacycheck.sh <the app's binary> <the helper's binary>"; exit 1; }
APP="$1"
HELPER="$2"
ALLOWED_ADDRESS="https://api.github.com/repos/SleepyVL/tundra/releases/latest"
FAILED=0

complain()
{
    echo "privacy check: $1"
    FAILED=1
}

refuse_symbols()
{
    local binary="$1" undefined
    shift
    undefined=$(nm -u -arch all "$binary")
    for pattern in "$@"; do
        if grep -qF -- "$pattern" <<< "$undefined"; then
            complain "$binary uses $pattern"
        fi
    done
}

refuse_frameworks()
{
    local binary="$1" linked
    shift
    linked=$(otool -L "$binary")
    for framework in "$@"; do
        if grep -qF -- "/$framework.framework/" <<< "$linked"; then
            complain "$binary links $framework.framework"
        fi
    done
}

addresses()
{
    strings -a -arch all "$1" | grep -oiE '(https?|wss?|ftp)://[^[:space:]"]*' | sort -u || true
}

for binary in "$APP" "$HELPER"; do
    if [ ! -f "$binary" ]; then
        echo "privacy check: no binary at $binary"
        exit 1
    fi
    refuse_symbols "$binary" NSURLConnection NSURLDownload NWConnection nw_connection CFNetwork CFHTTP CFSocket WKWebView \
        getaddrinfo gethostbyname inet_pton inet_addr
    refuse_frameworks "$binary" Network WebKit
done
refuse_symbols "$HELPER" URLSession URLRequest
refuse_frameworks "$HELPER" CFNetwork

while read -r symbol; do
    case "$symbol" in
        ""|NSURLSession|NSURLSessionConfiguration|NSHTTPURLResponse) ;;
        *) complain "$APP takes $symbol from CFNetwork" ;;
    esac
done <<< "$(nm -u -m -arch all "$APP" | sed -n 's/.* external \(.*\) (from CFNetwork)$/\1/p' | sed 's/^_OBJC_CLASS_\$_//' | sort -u)"

while IFS= read -r address; do
    [ -z "$address" ] || complain "$HELPER holds the address $address"
done <<< "$(addresses "$HELPER")"

FOUND=$(addresses "$APP")
while IFS= read -r address; do
    [ -z "$address" ] || [ "$address" = "$ALLOWED_ADDRESS" ] || complain "$APP holds the address $address"
done <<< "$FOUND"
if ! grep -qxF -- "$ALLOWED_ADDRESS" <<< "$FOUND"; then
    complain "$APP does not hold the one address it should, so this check may be looking in the wrong place"
fi

if [ "$FAILED" -ne 0 ]; then
    echo "privacy check FAILED"
    exit 1
fi
echo "  privacy check passed: the helper is offline, the app knows one address and uses only URLSession"
