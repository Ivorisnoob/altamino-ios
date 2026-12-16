#!/bin/zsh
# Builds an unsigned AltAmino.ipa for sideloading (AltStore / Sideloadly sign it on install).
# Usage: scripts/build-ipa.sh [output.ipa]
# The build number is the number in the file name (AltAmino-Native-19.ipa is build 19), else the
# commit count, so the app's launch log line says which IPA is installed.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/AltAmino.ipa}"
dd="$root/build/dd"
number="$(basename "$out" .ipa | grep -oE '[0-9]+$' || true)"
number="${number:-$(git -C "$root" rev-list --count HEAD)}"
xcodebuild -project "$root/iOS/AltAmino.xcodeproj" -scheme AltAmino -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dd" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" CURRENT_PROJECT_VERSION="$number" -quiet build
rm -rf "$root/build/ipa" && mkdir -p "$root/build/ipa/Payload"
cp -R "$dd/Build/Products/Release-iphoneos/AltAmino.app" "$root/build/ipa/Payload/"
mkdir -p "$(dirname "$out")"
(cd "$root/build/ipa" && rm -f "$out" && zip -qry "$out" Payload)
echo "built $out (build $number)"
