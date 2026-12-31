#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p ../build
for src in Console Studio; do
  sed -E 's/@Environment\(.*accessibilityReduceMotion\) (private )?var (still|reduceMotion)$/let \2 = CommandLine.arguments.contains("still")/; s/@Environment\(.*accessibilityReduceTransparency\) (private )?var opaque$/let opaque = CommandLine.arguments.contains("opaque")/' "../$src.swift" > "../build/$src.swift"
done
swiftc ../Configuration.swift main.swift Animate.swift ../build/{Console,Studio}.swift ../MenuSummary.swift ../MicModel.swift ../Language.swift ../{Transport,Routes,Pairing,BufferMode}.swift -o ../build/Demo
../build/Demo receive switch
../build/Demo light
../build/Demo send
../build/Demo offline opaque still
../build/Demo setup
../build/Demo animate
