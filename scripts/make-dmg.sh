#!/bin/bash
# Packs build/Unsaid.app into a disk image with an Applications folder to drag it to.
#
#   scripts/make-dmg.sh build/release/Unsaid.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

image=$1
work=$(mktemp -d)
clean() { hdiutil detach -quiet -force "$work/disk" 2>/dev/null || true; rm -rf "$work"; }
trap clean EXIT
# macOS sometimes looks through a new disk just when it has to be closed.
patiently() { for _ in 1 2 3 4 5; do "$@" && return; sleep 2; done; "$@"; }

mkdir "$work/contents" "$work/disk"
ditto build/Unsaid.app "$work/contents/Unsaid.app"
ln -s /Applications "$work/contents/Applications"
patiently hdiutil create -quiet -ov -fs HFS+ -volname Unsaid -srcfolder "$work/contents" -format UDRW "$work/draft.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$work/disk" "$work/draft.dmg"
scripts/swift.sh scripts/dmg-layout.swift "$work/disk"
rm -rf "$work/disk/.fseventsd" "$work/disk/.Trashes"
patiently hdiutil detach -quiet "$work/disk"

mkdir -p "$(dirname "$image")"
rm -f "$image"
hdiutil convert -quiet "$work/draft.dmg" -format ULMO -o "$image"
hdiutil verify -quiet "$image"
echo "Made $image"
