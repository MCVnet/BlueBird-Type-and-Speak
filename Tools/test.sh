#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/local
export CLANG_MODULE_CACHE_PATH="$PWD/.build/local/clang"
swiftc -swift-version 6 -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    Sources/TypeAndSpeak/{Domain,LocalModel,Accessibility}.swift \
    Tests/TypeAndSpeakTests/TypeAndSpeakTests.swift -o .build/local/selftest
.build/local/selftest
