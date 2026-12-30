#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build
swiftc tests/unpair/main.swift PairControl.swift MicModel.swift Language.swift Recovery.swift Transport.swift Routes.swift -o build/Unpair
build/Unpair
