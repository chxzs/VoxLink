#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build
swiftc tests/language/main.swift Language.swift -o build/LanguageTest
build/LanguageTest
python3 tests/language/coverage.py
