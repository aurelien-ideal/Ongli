#!/bin/zsh
set -eu
cd "${0:A:h}"
d=Ongli.app/Contents
mkdir -p $d/{MacOS,Resources}
tmp=$(mktemp -d)
for arch in arm64 x86_64; do
swiftc -target "$arch-apple-macosx14.0" -module-cache-path "${TMPDIR:-/tmp}/ongli-cache" main.swift Visual.swift Visits.swift Settings.swift Spaces.swift Keyboard.swift -o "$tmp/$arch"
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
<key>CFBundleVersion</key><string>16</string>
<key>CFBundleShortVersionString</key><string>1.12.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHumanReadableCopyright</key><string>Une création d’Aurélien Boyer</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Ongli utilise vos navigateurs pour retrouver, sélectionner et fermer vos onglets.</string>
</dict></plist>
PLIST
codesign --force --sign - Ongli.app
codesign --verify Ongli.app
