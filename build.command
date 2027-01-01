#!/bin/zsh
set -eu
cd "${0:A:h}"
d=Ongli.app/Contents
mkdir -p $d/{MacOS,Resources}
tmp=$(mktemp -d)
sparkle="${SPARKLE_DIR:-$tmp/sparkle}"
if [[ ! -d "$sparkle/Sparkle.framework" ]]; then
 mkdir -p "$sparkle"
 curl -fsSL https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-2.11.2.tar.xz -o "$tmp/s.tar.xz"
 echo "5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528  $tmp/s.tar.xz" | shasum -a 256 -c
 tar xf "$tmp/s.tar.xz" -C "$sparkle"
fi
mkdir -p "$d/Frameworks"
ditto "$sparkle/Sparkle.framework" "$d/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$d/Resources/Sparkle-LICENSE"
for arch in arm64 x86_64; do
swiftc -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -target "$arch-apple-macosx14.0" -module-cache-path "${TMPDIR:-/tmp}/ongli-cache" main.swift Visual.swift Visits.swift Settings.swift Spaces.swift Keyboard.swift -o "$tmp/$arch"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$d/MacOS/Ongli"
cp tabs.js $d/Resources/
cp LICENSE "$d/Resources/LICENSE"
cat > $d/Info.plist <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Ongli</string>
<key>CFBundleName</key><string>Ongli</string>
<key>CFBundleIdentifier</key><string>local.aurelien.ongli</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>18</string>
<key>SUFeedURL</key><string>https://aurelien-ideal.github.io/Ongli/appcast.xml</string>
<key>SUPublicEDKey</key><string>wdNUvZibysLUUYA6p8j1WZo6JvYQuRK9jAGf6I+idao=</string>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>SUAutomaticallyUpdate</key><false/>
<key>CFBundleShortVersionString</key><string>1.13.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHumanReadableCopyright</key><string>Une création d’Aurélien Boyer</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Ongli utilise vos navigateurs pour retrouver, sélectionner et fermer vos onglets.</string>
</dict></plist>
PLIST
codesign --force --sign - Ongli.app
codesign --verify Ongli.app
