#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build preview
swiftc tests/setup/main.swift Studio.swift MicModel.swift Language.swift Pairing.swift Routes.swift Transport.swift BufferMode.swift -o build/SetupTest
build/SetupTest
