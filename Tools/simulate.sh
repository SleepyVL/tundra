#!/bin/bash

set -euo pipefail
CONTENTS="$(cd "$(dirname "$0")/.." && pwd)/build/Tundra.app/Contents"

if [ ! -x "$CONTENTS/Helpers/tundra-helper" ]; then
    echo "Build it first with ./build.sh"
    exit 1
fi

EXTRA=()
if [ "${1:-}" = "--hot" ]; then
    EXTRA+=(--simulate-heat)
fi

FOLDER=$(mktemp -d /tmp/tundra-simulate.XXXXXX)
"$CONTENTS/Helpers/tundra-helper" --simulate --socket "$FOLDER/socket" --settings "$FOLDER/settings.json" \
    --state "$FOLDER/state.json" ${EXTRA[@]+"${EXTRA[@]}"} &
HELPER=$!
trap 'kill "$HELPER" 2>/dev/null || true; wait "$HELPER" 2>/dev/null || true; rm -rf "$FOLDER"' EXIT

echo "What the pretend fans are doing: $FOLDER/state.json"
"$CONTENTS/MacOS/Tundra" --socket "$FOLDER/socket" --open fans
