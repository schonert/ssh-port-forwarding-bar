#!/bin/sh
set -eu
cd "$(dirname "$0")"

version=$(cat VERSION)
name="SSH Port Forwarding Bar"
app=".build/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks" .build/AppIcon.iconset
build_executable() {
    swift build -c release -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' "$@"
}
if [ "$#" -eq 1 ] && { [ "$1" = "--universal" ] || [ "$1" = "--distribution" ]; }; then
    for arch in arm64 x86_64; do
        build_executable --arch "$arch"
    done
    xcrun lipo -create ".build/arm64-apple-macosx/release/$name" ".build/x86_64-apple-macosx/release/$name" \
        -output "$app/Contents/MacOS/$name"
elif [ "$#" -eq 0 ]; then
    build_executable
    cp "$(swift build -c release --show-bin-path)/$name" "$app/Contents/MacOS/$name"
else
    echo "Usage: ./make-app.sh [--universal | --distribution]" >&2
    exit 1
fi

# Preserve Sparkle's signed helpers, executable bits and versioned framework links.
sparkle=.build/artifacts/sparkle/Sparkle
framework="$app/Contents/Frameworks/Sparkle.framework"
if [ -d "$framework" ]; then rm -r "$framework"; fi
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"

swiftc Sources/SSHPortForwardingBar/ForwardIcon.swift packaging/Icon.swift -o .build/generate-icon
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
plist="$app/Contents/Info.plist"
if [ "${1:-}" = "--distribution" ]; then
    public_key=$(cat packaging/sparkle.pub)
    test "$(printf '%s' "$public_key" | base64 -D | wc -c)" -eq 32
    plutil -insert SUFeedURL -string 'https://github.com/schonert/ssh-port-forwarding-bar/releases/latest/download/appcast.xml' "$plist"
    plutil -insert SUPublicEDKey -string "$public_key" "$plist"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$plist"
    plutil -insert SURequireSignedFeed -bool YES "$plist"
    plutil -insert SURequireFeedBundleIdentifier -bool YES "$plist"
    plutil -insert SUAllowsPackageUpdates -bool NO "$plist"
    plutil -insert SUPromptUserOnFirstLaunch -bool YES "$plist"
    plutil -insert SUAutomaticallyUpdate -bool YES "$plist"
fi
plutil -lint "$plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
