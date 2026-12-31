#!/bin/bash
# Run from an interactive macOS user session. Only test identities are used.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc tests/configuration/main.swift Configuration.swift -o build/ConfigurationTest
build/ConfigurationTest
swiftc tests/routing/main.swift AudioRouting.swift -o build/Routing
build/Routing
swiftc tests/preferences/main.swift BufferMode.swift -o build/Settings
build/Settings
bash tests/language/run.sh
bash tests/run.sh
bash tests/recovery/run.sh
python3 tests/replay.py
bash tests/unpair/run.sh
bash tests/inputs/run.sh
