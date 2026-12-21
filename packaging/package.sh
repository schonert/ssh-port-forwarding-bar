#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./make-app.sh --universal
app="SSH Port Forwarding Bar"
xcrun lipo ".build/$app.app/Contents/MacOS/$app" -verify_arch arm64 x86_64
mkdir -p .build/packages
stage=$(mktemp -d .build/dmg.XXXXXX)
trap 'rm -rf "$stage"' EXIT
ditto ".build/$app.app" "$stage/$app.app"
ln -s /Applications "$stage/Applications"
name=ssh-port-forwarding-bar-macos-universal.dmg
hdiutil create -quiet -ov -format UDZO -fs HFS+ -volname "$app" -srcfolder "$stage" ".build/packages/$name"
cd .build/packages
shasum -a 256 "$name" > SHA256SUMS.txt
echo "Built .build/packages/$name"
