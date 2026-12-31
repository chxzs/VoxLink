#!/bin/bash
set -eu
cd "$(dirname "$0")"
swiftc ../Configuration.swift main.swift Animate.swift ../{Console,Studio,MenuSummary,MicModel,Language,Transport,Routes,Pairing,BufferMode}.swift -o ../build/Demo
../build/Demo receive centered languages
../build/Demo send languages
../build/Demo setup languages
cd ..
bash tests/menu/run.sh --localize -interfaceLanguage en
build/MenuTest --localize -interfaceLanguage zh-Hant
