#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ $(uname -m) != arm64 ]]; then
    echo "Dieser Build benötigt Apple Silicon." >&2
    exit 1
fi

app="$PWD/dist/Bluebird Type & Speak.app"
workspace="$PWD/.build/local"
mkdir -p "$workspace" dist
export CLANG_MODULE_CACHE_PATH="$workspace/clang"
runtime="${TYPE_AND_SPEAK_RUNTIME_DIR:-$workspace/llama-b13710}"
if [[ ! -x "$runtime/llama-server" ]]; then
    mkdir -p "$workspace/runtime-download"
    archive="$workspace/runtime-download/llama.tar.gz"
    curl -fL --retry 2 -o "$archive" 'https://github.com/ggml-org/llama.cpp/releases/download/b13710/llama-b13710-bin-macos-arm64.tar.gz'
    printf '%s  %s\n' b7230e12bf630c17c6a152aed77c5c9f9e2e154203013c0e54d5c1be7febb55d "$archive" | shasum -a 256 -c
    tar -xzf "$archive" -C "$workspace"
fi

swiftc -swift-version 6 -target arm64-apple-macosx14.0 -O -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    Sources/TypeAndSpeak/*.swift -o "$workspace/TypeAndSpeak"
swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" Tools/DrawIcon.swift "$workspace"

staging=$(mktemp -d "$workspace/bundle.XXXXXX")
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Bluebird Type & Speak.app"
mkdir -p "$bundle/Contents/"{MacOS,Resources,Frameworks}
cp "$workspace/TypeAndSpeak" "$bundle/Contents/MacOS/"
cp Resources/Info.plist "$bundle/Contents/"
cp "$workspace/AppIcon.icns" "$workspace/MenuIcon.png" "$workspace/MenuIcon@2x.png" "$bundle/Contents/Resources/"
cp "$runtime/llama-server" "$bundle/Contents/Frameworks/"
cp -P "$runtime"/libggml*.dylib "$runtime"/libllama.*.dylib "$runtime"/libllama-common*.dylib \
    "$runtime"/libllama-server-impl.dylib "$runtime"/libmtmd*.dylib "$bundle/Contents/Frameworks/"
cp "$runtime/LICENSE" "$bundle/Contents/Resources/llama.cpp-LICENSE.txt"

identity="${TYPE_AND_SPEAK_SIGNING_IDENTITY:--}"
sign=(codesign --force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    sign+=(--options runtime --timestamp)
fi
for binary in "$bundle/Contents/Frameworks/"*; do
    if [[ ! -L "$binary" ]]; then "${sign[@]}" "$binary"; fi
done
"${sign[@]}" "$bundle"
codesign --verify --deep --strict "$bundle"

if [[ -d "$app" ]]; then mv "$app" "$staging/previous.app"; fi
mv "$bundle" "$app"
printf 'App: %s\n' "$app"
if [[ "${1:-}" == "--open" ]]; then open "$app"; fi
