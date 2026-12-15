#!/bin/zsh
# Builds an unsigned AltAmino.ipa for sideloading with AltServer.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project AltAmino.xcodeproj -target AltAmino -configuration Release -sdk iphoneos \
  SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" -quiet build
rm -rf build/ipa && mkdir -p build/ipa/Payload
cp -R build/Release-iphoneos/AltAmino.app build/ipa/Payload/
(cd build/ipa && zip -qry ../AltAmino.ipa Payload)
echo "built $(pwd)/build/AltAmino.ipa"
