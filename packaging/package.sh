#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

# Keep Finder layout tools out of the system Python and the shipped app.
venv=.build/dmg-venv
if [ ! -x "$venv/bin/python" ]; then
    python3 -m venv "$venv"
fi
"$venv/bin/python" -m pip install --disable-pip-version-check -r packaging/macos-requirements.txt

./make-app.sh --distribution
app="SSH Port Forwarding Bar"
xcrun lipo ".build/$app.app/Contents/MacOS/$app" -verify_arch arm64 x86_64
mkdir -p .build/packages
stage=$(mktemp -d .build/dmg.XXXXXX)
trap 'rm -rf "$stage"' EXIT

# dmgbuild combines the two resolutions into one Finder background.
art=assets/dmg-background.png
sips -z 512 768 -s dpiWidth 72 -s dpiHeight 72 "$art" --out "$stage/background.png"
sips -s dpiWidth 144 -s dpiHeight 144 "$art" --out "$stage/background@2x.png"

name=ssh-port-forwarding-bar-macos-universal.dmg
"$venv/bin/dmgbuild" -s packaging/dmg-settings.py -D "background=$stage/background.png" "$app" "$stage/$name"
(cd "$stage" && shasum -a 256 "$name" > SHA256SUMS.txt)
mv "$stage/$name" "$stage/SHA256SUMS.txt" .build/packages/
echo "Built .build/packages/$name"
