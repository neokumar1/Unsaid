#!/bin/bash
# Builds build/Unsaid.app.
#   TRY=1   a copy to work on, "build/Unsaid Try.app", with settings of its own
set -euo pipefail
cd "$(dirname "$0")/.."

[[ $(uname -m) == arm64 ]] || { echo "Unsaid is for Apple silicon Macs." >&2; exit 1; }
scripts/swift.sh build -c release --product Unsaid
products=$(scripts/swift.sh build -c release --show-bin-path)

app=build/Unsaid${TRY:+ Try}.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Support/Info.plist "$app/Contents/Info.plist"
[[ -z ${TRY:-} ]] || plutil -replace CFBundleIdentifier -string io.github.neokumar1.Unsaid.debug "$app/Contents/Info.plist"
# macOS takes the icon with all its looks from Assets.car, and the plain one if that's missing.
[[ ! -f Support/Assets.car ]] || cp Support/Assets.car "$app/Contents/Resources/"
cp Support/Unsaid.icns Support/AppIcon.icon/Assets/letter.svg LICENSE Sources/Unsaid/Resources/* "$app/Contents/Resources/"
cp "$products/Unsaid" "$app/Contents/MacOS/Unsaid"
# The sandbox without internet access is what lets Unsaid promise that nothing leaves the Mac.
codesign --force --options runtime --timestamp=none --sign - --entitlements Support/Unsaid.entitlements "$app"
codesign --verify --strict "$app"
echo "Built $app"
