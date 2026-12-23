#!/bin/bash

set -euo pipefail
cd "$(dirname "$0")/.."

[ "$#" -eq 0 ] || { echo "Usage: Tools/release.sh   tests, builds and zips Tundra into build/. Publishes nothing."; exit 1; }

APP="build/Tundra.app"
VERSION=$(sed -n 's/.*static let version = "\(.*\)"/\1/p' Sources/TundraCore/Version.swift)
HELPER_VERSION=$(sed -n 's/.*static let helperVersion = "\(.*\)"/\1/p' Sources/TundraCore/Version.swift)
ZIP="build/Tundra-$VERSION.zip"

stop()
{
    echo "$1" >&2
    exit 1
}

[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || stop "The version in Version.swift is not a plain number: $VERSION"

check()
{
    local app="$1"
    codesign --verify --deep --strict "$app" || stop "The signature of $app is not right."
    [ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$VERSION" ] || stop "$app is not version $VERSION."
    [ "$("$app/Contents/Helpers/tundra-helper" --version)" = "$HELPER_VERSION" ] || stop "The helper in $app is not version $HELPER_VERSION."
    lipo "$app/Contents/MacOS/Tundra" -verify_arch x86_64 arm64 || stop "$app is not for both Intel and Apple silicon."
    lipo "$app/Contents/Helpers/tundra-helper" -verify_arch x86_64 arm64 || stop "The helper in $app is not for both Intel and Apple silicon."
}

rm -f "$ZIP"
./build.sh --test
./build.sh
check "$APP"

UNPACKED=$(mktemp -d "${TMPDIR:-/tmp}/tundra-release.XXXXXX")
trap 'rm -rf "$UNPACKED"' EXIT
ditto -c -k --norsrc --noextattr --noqtn --noacl --keepParent "$APP" "$UNPACKED/Tundra.zip"
ditto -x -k "$UNPACKED/Tundra.zip" "$UNPACKED"
check "$UNPACKED/Tundra.app"
mv "$UNPACKED/Tundra.zip" "$ZIP"

echo
echo "Made $ZIP, with helper $HELPER_VERSION. Nothing was published."
shasum -a 256 "$ZIP"
echo "To publish it, make a release with the tag v$VERSION and add that file to it."
