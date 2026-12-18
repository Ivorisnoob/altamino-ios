#!/bin/zsh
# Adds a released IPA to source.json, the SideStore/AltStore source, as the newest version.
# Usage: scripts/add-to-source.sh <path/to/AltAmino-X.Y.ipa> <release tag> ["what's new"]
# The IPA must be the same file that is attached to the GitHub release <tag>.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
ipa="$1"; tag="$2"; notes="${3:-}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$ipa" 'Payload/*.app/Info.plist' -d "$tmp"
plist=("$tmp"/Payload/*.app/Info.plist)
read_key() { plutil -extract "$1" raw -o - "$plist[1]"; }
version="$(read_key CFBundleShortVersionString)"
build="$(read_key CFBundleVersion)"
minos="$(read_key MinimumOSVersion)"
size="$(stat -f %z "$ipa")"
url="https://github.com/Ivorisnoob/altamino-ios/releases/download/$tag/$(basename "$ipa")"
date="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
jq --arg v "$version" --arg b "$build" --arg m "$minos" --argjson s "$size" \
   --arg u "$url" --arg d "$date" --arg n "$notes" '
  .apps[0] |= (
    .versions = [{version: $v, buildVersion: $b, date: $d, localizedDescription: $n,
                  downloadURL: $u, size: $s, minOSVersion: $m}]
                + [.versions[] | select(.buildVersion != $b)]
    | .version = $v | .versionDate = $d | .versionDescription = $n
    | .downloadURL = $u | .size = $s)' "$root/source.json" > "$tmp/source.json"
mv "$tmp/source.json" "$root/source.json"
echo "source.json: added $version ($build) from $tag"
