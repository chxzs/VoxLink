#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build preview
swiftc tests/menu/main.swift tests/menu/Motion.swift Studio.swift MicModel.swift Language.swift MenuSummary.swift BufferMode.swift Pairing.swift Transport.swift Routes.swift -o build/MenuTest
build/MenuTest "$@"
