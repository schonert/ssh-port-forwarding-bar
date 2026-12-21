#!/bin/sh
set -eu
cd "$(dirname "$0")"

version=$(cat VERSION)
name="SSH Port Forwarding Bar"
app=".build/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
if [ "$#" -eq 1 ] && [ "$1" = "--universal" ]; then
    for arch in arm64 x86_64; do
        swift build -c release --arch "$arch"
    done
    xcrun lipo -create ".build/arm64-apple-macosx/release/$name" ".build/x86_64-apple-macosx/release/$name" \
        -output "$app/Contents/MacOS/$name"
elif [ "$#" -eq 0 ]; then
    swift build -c release
    cp "$(swift build -c release --show-bin-path)/$name" "$app/Contents/MacOS/$name"
else
    echo "Usage: ./make-app.sh [--universal]" >&2
    exit 1
fi

swiftc Sources/Porti/ForwardIcon.swift packaging/Icon.swift -o .build/generate-icon
.build/generate-icon .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleIdentifier</key><string>com.github.schonert.porti</string>
    <key>CFBundleExecutable</key><string>$name</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
