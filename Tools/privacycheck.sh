#!/bin/bash

set -euo pipefail

[ "$#" -gt 0 ] || { echo "usage: Tools/privacycheck.sh <binary> [more binaries]"; exit 1; }
FAILED=0

for BINARY in "$@"; do
    if [ ! -f "$BINARY" ]; then
        echo "privacy check: no binary at $BINARY"
        exit 1
    fi

    UNDEFINED=$(nm -u "$BINARY")
    for pattern in URLSession NSURLConnection NWConnection nw_connection CFNetwork CFHTTP CFSocket WKWebView getaddrinfo gethostbyname inet_pton inet_addr; do
        if printf '%s\n' "$UNDEFINED" | grep -qF -- "$pattern"; then
            echo "privacy check: $BINARY uses $pattern"
            FAILED=1
        fi
    done

    LINKED=$(otool -L "$BINARY")
    for framework in Network.framework CFNetwork.framework WebKit.framework; do
        if printf '%s\n' "$LINKED" | grep -qF -- "/$framework/"; then
            echo "privacy check: $BINARY links $framework"
            FAILED=1
        fi
    done
done

if [ "$FAILED" -ne 0 ]; then
    echo "privacy check FAILED"
    exit 1
fi
echo "  privacy check passed: no internet symbols, no network frameworks"
