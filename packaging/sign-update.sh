#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

key=${SPARKLE_PRIVATE_KEY:?Missing the Sparkle release signing key}
unset SPARKLE_PRIVATE_KEY
packages=${1:?Usage: ./packaging/sign-update.sh packages-directory}
tools=.build/artifacts/sparkle/Sparkle/bin
version=$(cat VERSION)
releases=https://github.com/schonert/ssh-port-forwarding-bar/releases
prefix="$releases/download/v$version/"
image=ssh-port-forwarding-bar-macos-universal.dmg

# Only sign this build, even if the package directory contains older releases.
stage=$(mktemp -d)
trap 'rm -r "$stage"' EXIT
cp "$packages/$image" "$stage/"
cat > "$stage/${image%.dmg}.md" <<NOTES
Restarting closes active tunnels. The app reconnects enabled ports when it reopens.

[View changes in $version]($releases/tag/v$version)
NOTES

printf '%s\n' "$key" | "$tools/generate_appcast" --ed-key-file - \
    --download-url-prefix "$prefix" --embed-release-notes --full-release-notes-url "$releases" "$stage"

# generate_appcast can warn and omit the DMG signature if the app embeds a different key.
feed="$stage/appcast.xml"
signature=$(xmllint --xpath "string(/rss/channel/item/enclosure/@*[local-name()='edSignature'])" "$feed")
if [ -z "$signature" ] || [ "$(xmllint --xpath 'string(/rss/channel/item/enclosure/@url)' "$feed")" != "$prefix$image" ] ||
    [ "$(xmllint --xpath "string(/rss/channel/item/*[local-name()='version'])" "$feed")" != "$version" ]; then
    echo "Missing or mismatched signed update for $version" >&2
    exit 1
fi
printf '%s\n' "$key" | "$tools/sign_update" --ed-key-file - --verify "$feed"
printf '%s\n' "$key" | "$tools/sign_update" --ed-key-file - --verify "$packages/$image" "$signature"
mv "$feed" "$packages/appcast.xml"
