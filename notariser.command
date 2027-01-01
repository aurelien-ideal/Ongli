#!/bin/zsh
set -eu
cd "${0:A:h}"
stage=$(mktemp -d)
mkdir "$stage/Ongli"
ditto Ongli.app "$stage/Ongli/Ongli.app"
cp LICENSE Installation.txt "$stage/Ongli/"
cd "$stage"
app=Ongli/Ongli.app
echo "Dossier de travail : $stage"
cat > apple-events.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>
PLIST
if [[ "${1:-}" = --test ]]; then
 codesign --force --options runtime --entitlements apple-events.plist --sign - "$app"
else
 fw="$app/Contents/Frameworks/Sparkle.framework"
 base="$fw/Versions/B"
 for component in "$base"/XPCServices/*.xpc "$base/Autoupdate" "$base/Updater.app" "$fw"; do
  codesign --force --options runtime --timestamp --sign "$ONGLI_IDENTITY" "$component"
 done
 codesign --force --options runtime --entitlements apple-events.plist --timestamp --sign "${ONGLI_IDENTITY:?Developer ID Application requis}" "$app"
fi
codesign --verify --deep --strict --all-architectures "$app"
"$app/Contents/MacOS/Ongli" --test
if [[ "${1:-}" = --test ]]; then exit 0; fi
ditto -c -k --keepParent "$app" submit.zip
xcrun notarytool submit submit.zip --keychain-profile Ongli --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
ditto -c -k --keepParent Ongli Ongli-Mac.zip
: "${SPARKLE_DIR:?Indique le dossier de la distribution Sparkle}"
sign="$SPARKLE_DIR/bin/sign_update"
attrs=$("$sign" --account ongli-release Ongli-Mac.zip)
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Contents/Info.plist")
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>Ongli</title>
<item>
<title>Ongli $version</title>
<sparkle:version>$build</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
<description><![CDATA[<a href="https://github.com/aurelien-ideal/Ongli/releases/tag/v$version">Découvrir les nouveautés</a>]]></description>
<enclosure url="https://github.com/aurelien-ideal/Ongli/releases/download/v$version/Ongli-Mac.zip" type="application/octet-stream" $attrs/>
</item></channel></rss>
XML
