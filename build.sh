#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
stage=$(mktemp -d "$PWD/build/package.XXXXXXXX")
app="$stage/VoxLink.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp receiver.swift build/main.swift
swiftc -O -target arm64-apple-macos14.0 build/main.swift Configuration.swift AudioRouting.swift Transport.swift Routes.swift Recovery.swift BufferMode.swift -o build/receive
swiftc -target arm64-apple-macos14.0 main.swift Configuration.swift AudioRouting.swift Sender.swift MicModel.swift Language.swift Microphones.swift Console.swift Studio.swift MenuSummary.swift Transport.swift Routes.swift Recovery.swift BufferMode.swift Pairing.swift PairControl.swift -o build/VoxLink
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
    mkdir -p compiled-icons
    xcrun actool --output-format human-readable-text --platform macosx --minimum-deployment-target 14.0 \
        --compile compiled-icons --app-icon AppIcon \
        --output-partial-info-plist compiled-icons/icon.plist Assets.xcassets
    for key in CFBundleIconName CFBundleIconFile; do
        test "$(plutil -extract "$key" raw compiled-icons/icon.plist)" = \
             "$(plutil -extract "$key" raw "$app/Contents/Info.plist")"
    done
    cp compiled-icons/{AppIcon.icns,Assets.car} "$app/Contents/Resources/"
)
codesign -fs - "$app/Contents/MacOS/receive"
codesign -fs - "$app"
codesign --verify --deep --strict "$app"
if [[ -e build/VoxLink.app ]]; then
    swift -e '
        import Foundation
        let target = URL(fileURLWithPath: "build/VoxLink.app")
        let candidate = URL(fileURLWithPath: CommandLine.arguments[1])
        _ = try FileManager.default.replaceItemAt(target, withItemAt: candidate, options: .usingNewMetadataOnly)
    ' "$app"
else
    mv "$app" build/VoxLink.app
fi
rmdir "$stage"
codesign --verify --deep --strict build/VoxLink.app
echo "$PWD/build/VoxLink.app"
