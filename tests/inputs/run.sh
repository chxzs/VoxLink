#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build
swiftc tests/inputs/main.swift PairControl.swift MicModel.swift Language.swift Transport.swift Routes.swift Recovery.swift -o build/InputTest
build/InputTest
build/InputTest delay
