#!/bin/bash

set -euo pipefail
cd "$(dirname "$0")"

TEST=0
for arg in "$@"; do
    case "$arg" in
        --test) TEST=1 ;;
        -h|--help)
            echo "Usage: ./build.sh [--test]"
            echo "  (nothing)   build the app and its helper into build/"
            echo "  --test      build and run the tests instead of the app"
            exit 0
            ;;
        *) echo "Unknown option: $arg"; exit 1 ;;
    esac
done

APP_NAME="Tundra"
BUNDLE_ID="uk.stewart.tundra"
HELPER_NAME="tundra-helper"
MINIMUM="12.0"
VERSION=$(sed -n 's/.*static let version = "\(.*\)"/\1/p' Sources/TundraCore/Version.swift)

sdk_major()
{
    xcrun --sdk macosx --show-sdk-version 2>/dev/null | cut -d. -f1
}

XCODE="/Applications/Xcode.app/Contents/Developer"
if [ "$(sdk_major)" -lt 26 ] 2>/dev/null && [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$XCODE" ]; then
    export DEVELOPER_DIR="$XCODE"
fi
SDK_MAJOR=$(sdk_major)
if [ "${SDK_MAJOR:-0}" -lt 26 ]; then
    echo "Tundra needs the macOS 26 SDK or newer, this Mac has ${SDK_MAJOR:-none}."
    echo "Update Xcode or the Command Line Tools and try again."
    exit 1
fi

if grep -rlE 'import IOKit|Date\(\)|DispatchTime|clock_gettime' Sources/TundraCore; then
    echo "The files above must not use IOKit or a clock."
    exit 1
fi

CORE=(Sources/TundraCore/*.swift)
UPDATES=(Sources/TundraCore/Updates/*.swift)
SMC=(Sources/TundraSMC/*.swift)
HELPER=(Sources/Helper/*.swift)
APP=()
while IFS= read -r file; do
    APP+=("$file")
done < <(find Sources/App -name '*.swift' | sort)

compile()
{
    local arch="$1" output="$2"
    shift 2
    xcrun --sdk macosx swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos$MINIMUM" "$@" -o "$output"
}

universal()
{
    local output="$1"
    shift
    compile x86_64 "build/parts/x86_64" "$@"
    compile arm64 "build/parts/arm64" "$@"
    lipo -create build/parts/x86_64 build/parts/arm64 -output "$output"
}

mkdir -p build/parts

if [ "$TEST" -eq 1 ]; then
    echo "Building the tests"
    ARCH=$(uname -m)
    compile "$ARCH" build/parts/helper-under-test -framework IOKit "${CORE[@]}" "${SMC[@]}" "${HELPER[@]}"
    LOGIC=()
    for file in "${HELPER[@]}"; do
        [ "$(basename "$file")" = "HelperMain.swift" ] || LOGIC+=("$file")
    done
    compile "$ARCH" build/TundraTests -framework IOKit "${CORE[@]}" "${UPDATES[@]}" "${SMC[@]}" "${LOGIC[@]}" \
        Sources/App/HelperClient.swift Sources/App/Formatting.swift Sources/App/LocalReader.swift Sources/App/Symbols.swift \
        Sources/App/Updater.swift Tests/*.swift
    echo "Running the tests"
    echo
    build/TundraTests build/parts/helper-under-test
    exit $?
fi

BUNDLE="build/$APP_NAME.app"
CONTENTS="$BUNDLE/Contents"

echo "Building $APP_NAME $VERSION"
rm -rf "$BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"

if [ ! -f Resources/AppIcon.icns ] || [ Tools/makeicon.swift -nt Resources/AppIcon.icns ]; then
    echo "  drawing the app icon"
    mkdir -p Resources
    ICONSET="build/$APP_NAME.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    xcrun --sdk macosx swift Tools/makeicon.swift "$ICONSET" >/dev/null
    iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
    rm -rf "$ICONSET"
fi
cp Resources/AppIcon.icns "$CONTENTS/Resources/AppIcon.icns"
install -m 755 install.sh uninstall.sh "$CONTENTS/Resources/"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleDevelopmentRegion</key><string>en-GB</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>$MINIMUM</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticTermination</key><false/>
</dict>
</plist>
PLIST

echo "  compiling the helper"
universal "$CONTENTS/Helpers/$HELPER_NAME" -framework IOKit "${CORE[@]}" "${SMC[@]}" "${HELPER[@]}"
echo "  compiling the app"
universal "$CONTENTS/MacOS/$APP_NAME" -framework AppKit -framework SwiftUI -framework ServiceManagement -framework IOKit \
    "${CORE[@]}" "${UPDATES[@]}" "${SMC[@]}" "${APP[@]}"
rm -rf build/parts

echo "  checking privacy"
Tools/privacycheck.sh "$CONTENTS/MacOS/$APP_NAME" "$CONTENTS/Helpers/$HELPER_NAME"

echo "  signing"
codesign --force --sign - --options runtime --identifier "$BUNDLE_ID.helper" "$CONTENTS/Helpers/$HELPER_NAME"
codesign --force --sign - --options runtime "$BUNDLE"

echo
echo "Built $BUNDLE"
echo "Try it with pretend fans:  Tools/simulate.sh"
echo "Install the helper on a MacBook with fans:  sudo bash ./install.sh"
