#!/bin/bash
set -eu
cd "$(dirname "$0")"
cache="${TMPDIR:-/tmp}/barline-swift-$(id -u)"
mkdir -p "$cache/Barline.iconset"
mkdir -p Build/Barline.app/Contents/{MacOS,Resources}
contents=Build/Barline.app/Contents
cp Info.plist "$contents/"
cp Shared/engine.js Controller/device_Barline.py Dist/{suno.cjs,Notices.txt} "$contents/Resources/"
swiftc -module-cache-path "$cache/cache" Tests/Icon.swift -o "$cache/icon"
"$cache/icon" "$cache/Barline.iconset" "$contents/Resources/Barline.icns"
swiftc -swift-version 5 -O -file-prefix-map "$PWD=Barline" -debug-prefix-map "$PWD=Barline" -target arm64-apple-macosx14.0 -module-cache-path "$cache/cache" Sources/*.swift -o "$contents/MacOS/Barline"
codesign --force --sign - --timestamp=none Build/Barline.app
codesign --verify --strict Build/Barline.app
echo "Built $PWD/Build/Barline.app"
