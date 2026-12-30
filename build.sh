#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
app="$PWD/build/VoxLink.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp receiver.swift build/main.swift
swiftc -O -target arm64-apple-macos14.0 build/main.swift AudioRouting.swift Transport.swift Routes.swift Recovery.swift BufferMode.swift -o build/receive
swiftc -target arm64-apple-macos14.0 main.swift AudioRouting.swift Sender.swift MicModel.swift Language.swift Microphones.swift Console.swift Studio.swift MenuSummary.swift Transport.swift Routes.swift Recovery.swift BufferMode.swift Pairing.swift PairControl.swift -o build/VoxLink
cp build/{VoxLink,receive} "$app/Contents/MacOS/"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
for lang in en zh-Hans zh-Hant; do
    plutil -lint "Resources/$lang.lproj/InfoPlist.strings"
    cp -R "Resources/$lang.lproj" "$app/Contents/Resources/"
done
(
    cd build
    swift ../tools/Icon.swift
    iconutil -c icns VoxLink.iconset -o "$app/Contents/Resources/VoxLink.icns"
)
codesign -fs - "$app/Contents/MacOS/receive"
codesign -fs - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
