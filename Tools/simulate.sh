#!/bin/bash

set -euo pipefail
CONTENTS="$(cd "$(dirname "$0")/.." && pwd)/build/Tundra.app/Contents"
HELPER="$CONTENTS/Helpers/tundra-helper"

if [ ! -x "$HELPER" ]; then
    echo "Build it first with ./build.sh" >&2
    exit 1
fi

usage()
{
    echo "Usage: Tools/simulate.sh [kind of Mac] [--hot] [--update <version>]"
    echo "  Kinds: $("$HELPER" --help | sed -n '/--simulate-mac/{n;s/^ *//p;}')"
    echo "  Without one it is intel-2019, the 16-inch 2019 MacBook Pro."
    echo "  --hot   a processor that is stuck too hot"
    echo "  --update 9.9   as if that version were out, without asking GitHub. Also none and offline."
}

MAC=""
HOT=0
UPDATE=()
while [ "$#" -gt 0 ]; do
    arg="$1"
    shift
    case "$arg" in
        --hot) HOT=1 ;;
        --update)
            [ "$#" -gt 0 ] || { echo "--update needs a version." >&2; exit 1; }
            UPDATE=(--pretend-update "$1")
            shift
            ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "Unknown option: $arg" >&2; usage >&2; exit 1 ;;
        *)
            [ -z "$MAC" ] || { echo "Choose one kind of Mac, not two." >&2; exit 1; }
            MAC="$arg"
            ;;
    esac
done
MAC="${MAC:-intel-2019}"

RESULT=0
ANSWER="$("$HELPER" --check --simulate --simulate-mac "$MAC" 2>/dev/null)" || RESULT=$?
if [ "$RESULT" -gt 1 ]; then
    echo "There is no pretend Mac called $MAC." >&2
    usage >&2
    exit 1
fi
echo "Pretending to be $MAC. $ANSWER"

if [ "$RESULT" -eq 1 ] && [ "$HOT" -eq 1 ]; then
    echo "The heat protection needs fans it can control, so --hot does nothing on this one." >&2
    exit 1
fi

FOLDER=$(mktemp -d /tmp/tundra-simulate.XXXXXX)
RUNNING=""
trap '[ -z "$RUNNING" ] || { kill "$RUNNING" 2>/dev/null || true; wait "$RUNNING" 2>/dev/null || true; }; rm -rf "$FOLDER"' EXIT

if [ "$RESULT" -eq 0 ]; then
    EXTRA=()
    if [ "$HOT" -eq 1 ]; then
        EXTRA+=(--simulate-heat)
    fi
    "$HELPER" --simulate --simulate-mac "$MAC" --socket "$FOLDER/socket" --settings "$FOLDER/settings.json" \
        --state "$FOLDER/state.json" ${EXTRA[@]+"${EXTRA[@]}"} &
    RUNNING=$!
    echo "What the pretend fans are doing: $FOLDER/state.json"
fi

"$CONTENTS/MacOS/Tundra" --socket "$FOLDER/socket" --pretend "$MAC" --open fans ${UPDATE[@]+"${UPDATE[@]}"}
