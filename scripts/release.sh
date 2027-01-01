#!/bin/bash
# Makes everything a release needs in build/release: Unsaid.dmg, its checksum and the notes.
#
#   scripts/release.sh          to try it out
#   scripts/release.sh v1.0.0   also checks that the tag fits the version
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
[[ $# -eq 0 || $1 == "v$version" ]] || fail "The tag is $1, but Support/Info.plist says $version."

out=build/release
rm -rf "$out"
mkdir -p "$out"
awk -v heading="## $version" 'index($0, "## ") == 1 { on = index($0, heading) == 1; next } on' CHANGELOG.md > "$out/notes.md"
grep -q '[^[:space:]]' "$out/notes.md" || fail "CHANGELOG.md says nothing about $version."
cat >> "$out/notes.md" <<'EOF'

**Install:** open `Unsaid.dmg` and drag Unsaid onto Applications. The first time you open it, macOS warns you, because Unsaid isn't signed with a paid Apple developer account. Click **Done**, then go to **System Settings > Privacy & Security** and click **Open Anyway**. [Here's why, and how to check your download](https://github.com/neokumar1/Unsaid#install).

For Macs with Apple silicon and macOS 26 or later.
EOF

scripts/bundle.sh
scripts/make-dmg.sh "$out/Unsaid.dmg"
(cd "$out" && shasum -a 256 Unsaid.dmg > Unsaid.dmg.sha256)

# What people get has to be what was built.
check=$(mktemp -d)
trap 'hdiutil detach -quiet -force "$check" 2>/dev/null || true; rmdir "$check" 2>/dev/null || true' EXIT
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$check" "$out/Unsaid.dmg"
codesign --verify --strict --deep "$check/Unsaid.app"
diff -r build/Unsaid.app "$check/Unsaid.app"
[[ $(readlink "$check/Applications") == /Applications && -s "$check/.DS_Store" && -s "$check/.background.tiff" ]] || fail "The installer's window isn't complete."
echo "Made $out/Unsaid.dmg, version $version"
