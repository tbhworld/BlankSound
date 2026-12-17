#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-Build}/BlankSound.app"
mode="${2:-Release}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
args=()
if [[ "$mode" == "QA" ]]; then args+=(-D QA); else args+=(-O); fi
mkdir -p "$out/Contents/"{MacOS,Resources}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
clang -target arm64-apple-macosx15.0 -O3 -c Sources/DSP.c -o "$tmp/dsp.o"
xcrun swiftc -framework Accelerate -module-name BlankSound -whole-module-optimization -emit-const-values-path "$tmp/values.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend Protocols.json -import-objc-header Sources/DSP.h "$tmp/dsp.o" -swift-version 5 -target arm64-apple-macosx15.0 -parse-as-library "${args[@]}" "$PWD"/Sources/Transport/*.swift "$PWD"/Sources/Tap/*.swift "$PWD"/Sources/*.swift -o "$out/Contents/MacOS/BlankSound"
mkdir -p "$out/Contents/Helpers"
xcrun swiftc -O -target arm64-apple-macosx15.0 Player/main.swift -o "$out/Contents/Helpers/BlankPlayer"
codesign --force --sign - "$out/Contents/Helpers/BlankPlayer"
version=$(cat ../update/version.txt)
[[ "$version" = "$(plutil -extract CFBundleShortVersionString raw Info.plist)" ]] || { echo "Check update/version.txt"; exit 1; }
helpers=$(cd "$out/Contents/Helpers" && pwd)
(cd ../update && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o "$helpers/BlankUpdate" .)
codesign --force --sign - "$helpers/BlankUpdate"
cp Info.plist "$out/Contents/"
if [[ "$mode" == "QA" ]]; then /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.blankworld.BlankSound.PorcelainQA' "$out/Contents/Info.plist"; fi
cp -R Resources/* "$out/Contents/Resources/"
python3 ../artwork/build.py "$out/Contents/Resources/Models"
cp ../update/GO-LICENSE.txt "$out/Contents/Resources/"
if [[ "$mode" == "QA" ]]; then /usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$out/Contents/Info.plist"; fi
./Intents.sh "$tmp" "$out"
codesign --force --sign - "$out"
codesign --verify --strict "$out"
