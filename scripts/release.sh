#!/bin/bash
# Makes a release from what's on main: dist/urchin.dmg, which people download and installed copies
# update from, and dist/appcast.xml, which offers it to them. It publishes nothing.
# Needs, in the login keychain: the Developer ID certificate, the notarytool profile `notarization`, and
# Sparkle's private key under the account `urchin`.
set -euo pipefail
cd "$(dirname "$0")/.."
IDENTITY="Developer ID Application: Alexander Whalen (TA2LQ3B5QN)"

git fetch --quiet origin main
if [ -n "$(git status --porcelain)" ] || [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "Commit and push to main first: a release is built from what's there." >&2
  exit 1
fi

VERSION=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' Urchin.xcodeproj/project.pbxproj | head -1)
# Sparkle compares build numbers, so each release needs a higher one.
BUILD=$(git rev-list --count HEAD)
WORK=build/release
APP=$WORK/export/Urchin.app
DMG=dist/urchin.dmg
rm -rf "$WORK/export" "$WORK/dmg" dist
mkdir -p "$WORK/dmg/.background" dist

xcode() { xcodebuild -quiet -project Urchin.xcodeproj -scheme Urchin -derivedDataPath "$WORK" "$@"; }
notarize() { xcrun notarytool submit "$1" --keychain-profile notarization --wait; }

xcode test -destination 'platform=macOS'
xcode archive -destination 'generic/platform=macOS' -archivePath "$WORK/Urchin.xcarchive" CURRENT_PROJECT_VERSION="$BUILD"
xcodebuild -quiet -exportArchive -archivePath "$WORK/Urchin.xcarchive" -exportPath "$WORK/export" \
  -exportOptionsPlist scripts/ExportOptions.plist

# The app gets a ticket of its own, so it opens offline once it's out of the DMG.
ditto -c -k --keepParent "$APP" "$WORK/Urchin.zip"
notarize "$WORK/Urchin.zip"
xcrun stapler staple "$APP"

STAGE=$WORK/dmg
ditto "$APP" "$STAGE/Urchin.app"
ln -s /Applications "$STAGE/Applications"
cp scripts/dmg/background.png "$STAGE/.background/"
cp scripts/dmg/dsstore "$STAGE/.DS_Store"
cp "$APP/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns"
# The disk only shows its icon if it's marked to, and the mark doesn't carry over from the folder.
hdiutil create -quiet -ov -volname Urchin -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/disk.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$WORK/disk" "$WORK/disk.dmg"
SetFile -a C "$WORK/disk"
hdiutil detach -quiet "$WORK/disk"
hdiutil convert -quiet "$WORK/disk.dmg" -format ULMO -o "$DMG"
codesign -s "$IDENTITY" --timestamp "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"

SIGNATURE=$("$WORK/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" --account urchin "$DMG")
cat > dist/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Urchin</title>
    <item>
      <title>$VERSION</title>
      <pubDate>$(LC_ALL=C date '+%a, %d %b %Y %H:%M:%S %z')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(plutil -extract LSMinimumSystemVersion raw "$APP/Contents/Info.plist")</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[$(cat notes.md)]]></description>
      <enclosure url="https://github.com/Awhalen1999/urchin/releases/download/v$VERSION/urchin.dmg" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
XML
echo "Made $DMG and dist/appcast.xml: Urchin $VERSION, build $BUILD"
