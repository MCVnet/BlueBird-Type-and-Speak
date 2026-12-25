#!/bin/bash
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 /absolute/path/to/llama-server /absolute/path/to/model.gguf" >&2
    exit 2
fi
cd "$(dirname "$0")/.."
mkdir -p .build/local
export CLANG_MODULE_CACHE_PATH="$PWD/.build/local/clang"
swiftc -swift-version 6 -O -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    Sources/TypeAndSpeak/{Domain,LocalModel}.swift Tools/Benchmark.swift -o .build/local/benchmark
sandbox-exec -f Tools/offline.sb .build/local/benchmark "$1" "$2" &
benchmark=$!
peak=0
while kill -0 "$benchmark" 2>/dev/null; do
    for child in $(pgrep -P "$benchmark" llama-server || true); do
        rss=$(ps -o rss= -p "$child" | tr -d ' ' || true)
        if [[ -n "$rss" && "$rss" -gt "$peak" ]]; then peak="$rss"; fi
    done
    sleep 0.25
done
wait "$benchmark"
printf 'llama-server peak RSS sampled every 250 ms: %s KiB\n' "$peak"
