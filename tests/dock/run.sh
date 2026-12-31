#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
testapp=build/VoxLinkDockTest.app
mkdir -p "$testapp/Contents/"{MacOS,Resources}
cp build/VoxLink.app/Contents/Resources/{AppIcon.icns,Assets.car} "$testapp/Contents/Resources/"
plist="$testapp/Contents/Info.plist"
cp build/VoxLink.app/Contents/Info.plist "$plist"
plutil -replace CFBundleIdentifier -string io.github.chxzs.voxlink.docktest "$plist"
plutil -replace CFBundleDisplayName -string VoxLinkDockTest "$plist"
plutil -replace CFBundleName -string VoxLinkDockTest "$plist"
plutil -replace CFBundleExecutable -string VoxLinkDockTest "$plist"
swiftc Configuration.swift -target arm64-apple-macos14.0 tests/dock/main.swift Console.swift Studio.swift MenuSummary.swift MicModel.swift Language.swift Transport.swift Routes.swift Pairing.swift BufferMode.swift -o "$testapp/Contents/MacOS/VoxLinkDockTest"
codesign -fs - "$testapp"
"$testapp/Contents/MacOS/VoxLinkDockTest" "$@"
