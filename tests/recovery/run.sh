#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build
# Deterministic PCM for a ten-second dropout. No microphone or installed voices.
python3 - <<'FIXTURE'
import pathlib, random
data = random.Random(25).getrandbits(900 * 960 * 8).to_bytes(900 * 960, 'little')
pathlib.Path("build/fixture.pcm").write_bytes(data)
FIXTURE
swiftc -O tests/recovery/main.swift Recovery.swift Transport.swift -o build/CheckRecovery
build/CheckRecovery
cmp build/fixture.pcm build/recovered.pcm
