#!/bin/zsh
set -eu
cd "${0:A:h}"
./build.command
stage=$(mktemp -d)
mkdir "$stage/Ongli"
ditto --noextattr --norsrc Ongli.app "$stage/Ongli/Ongli.app"
cp Installation.txt "$stage/Ongli/"
cp LICENSE "$stage/Ongli/LICENSE"
ditto -c -k --norsrc --keepParent "$stage/Ongli" "$stage/Ongli-Mac.zip"
ditto -x -k "$stage/Ongli-Mac.zip" "$stage/check"
app="$stage/check/Ongli/Ongli.app"
codesign --verify --strict --all-architectures "$app"
arches=$(lipo -archs "$app/Contents/MacOS/Ongli")
[[ "$arches" == *arm64* && "$arches" == *x86_64* ]] || exit 1
"$app/Contents/MacOS/Ongli" --test
cp "$stage/Ongli-Mac.zip" Ongli-Mac.zip
