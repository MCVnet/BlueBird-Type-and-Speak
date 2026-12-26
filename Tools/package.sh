#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

app="$PWD/dist/Bluebird Type & Speak.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
filename="BlueBird-Type-and-Speak-$version-macos-arm64.dmg"
stage=$(mktemp -d "$PWD/dist/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

codesign --verify --deep --strict "$app"
mkdir "$stage/image"
ditto "$app" "$stage/image/Bluebird Type & Speak.app"
ln -s /Applications "$stage/image/Programme"
cp README.md docs/Abnahme.md docs/Abnahme-0.1.3.md "$stage/image/"

if [[ -n "${TYPE_AND_SPEAK_NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$stage/image/Bluebird Type & Speak.app" "$stage/app.zip"
    xcrun notarytool submit "$stage/app.zip" --keychain-profile "$TYPE_AND_SPEAK_NOTARY_PROFILE" --wait
    xcrun stapler staple "$stage/image/Bluebird Type & Speak.app"
    xcrun stapler validate "$stage/image/Bluebird Type & Speak.app"
fi
hdiutil create -quiet -volname 'Bluebird Type & Speak' -srcfolder "$stage/image" -format UDZO "$stage/$filename"
if [[ -n "${TYPE_AND_SPEAK_NOTARY_PROFILE:-}" ]]; then
    : "${TYPE_AND_SPEAK_SIGNING_IDENTITY:?Developer ID Application identity required}"
    codesign --force --timestamp --sign "$TYPE_AND_SPEAK_SIGNING_IDENTITY" "$stage/$filename"
    xcrun notarytool submit "$stage/$filename" --keychain-profile "$TYPE_AND_SPEAK_NOTARY_PROFILE" --wait
    xcrun stapler staple "$stage/$filename"
    xcrun stapler validate "$stage/$filename"
fi
hdiutil verify "$stage/$filename"
(cd "$stage" && shasum -a 256 "$filename" > "$filename.sha256")
mv -f "$stage/$filename" "$stage/$filename.sha256" dist/
(cd dist && shasum -c "$filename.sha256")
