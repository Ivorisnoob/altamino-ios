#!/bin/zsh
# Builds an unsigned AltAmino.ipa for sideloading (AltStore / Sideloadly sign it on install).
# Usage: scripts/build-ipa.sh [output.ipa]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/AltAmino.ipa}"
dd="$root/build/dd"
xcodebuild -project "$root/iOS/AltAmino.xcodeproj" -scheme AltAmino -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dd" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet build
rm -rf "$root/build/ipa" && mkdir -p "$root/build/ipa/Payload"
cp -R "$dd/Build/Products/Release-iphoneos/AltAmino.app" "$root/build/ipa/Payload/"
mkdir -p "$(dirname "$out")"
(cd "$root/build/ipa" && rm -f "$out" && zip -qry "$out" Payload)
echo "built $out"
