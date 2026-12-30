#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
cp Pairing.swift build/PairFlowTest.swift
cat >> build/PairFlowTest.swift <<'EOF'

extension PairFlow {
    func testAttach(_ connection: NWConnection,_ role:Bool){
        busy=true;asSender=role;attach(connection)
    }
}
EOF
swiftc tests/main.swift build/PairFlowTest.swift Routes.swift Transport.swift -o build/Checks
build/Checks
