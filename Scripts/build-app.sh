#!/bin/bash
# Builds Icy.app from the Swift package and signs it.
#
# Usage: Scripts/build-app.sh [debug|release]
#
# Signing: set ICY_SIGN_IDENTITY to a certificate name from
# `security find-identity -v -p codesigning` (an "Apple Development"
# certificate from a free Apple account works). A stable identity keeps
# the Accessibility and Screen Recording grants across rebuilds. Without
# it the app is signed ad hoc, and macOS asks for both permissions again
# after every build.
set -euo pipefail

configuration="${1:-release}"
root="$(cd "$(dirname "$0")/.." && pwd)"
output="$root/build"
app="$output/Icy.app"

cd "$root"
swift build -c "$configuration" --product Icy
binary="$(swift build -c "$configuration" --show-bin-path)/Icy"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Icy"
cp "$root/Sources/Icy/Resources/Info.plist" "$app/Contents/Info.plist"

# Copy SwiftPM resource bundles, if any.
for bundle in "$(dirname "$binary")"/*.bundle; do
    [ -e "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"
done

identity="${ICY_SIGN_IDENTITY:--}"
codesign --force --deep --options runtime \
    --entitlements "$root/Sources/Icy/Resources/Icy.entitlements" \
    --sign "$identity" "$app"

echo "Built $app (signed with: $identity)"
echo "Run it with: open \"$app\""
