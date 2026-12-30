#!/bin/zsh
# Standalone CLI and bundled plugin use the same binary. No Maxwell process required.
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build/coordination"
flags=(-O)
if [[ ${1:-} == test ]]; then
  out="$PWD/build/check"
  flags=(-Onone)
fi
mkdir -p "$out"
swiftc "${flags[@]}" -D MAXWELL_PLUGIN -swift-version 5 -target arm64-apple-macos14.0 -o "$out/mx" \
    ../../Sources/Install/OrderedJSON.swift ../sdk/MaxwellPlugin.swift mx/src/*.swift *.swift
cp plugin.json icon.svg "$out/"
if [[ ${1:-} == test ]]; then
  for test in mx/tests/test-core.sh mx/tests/test-hooks.sh test-plugin.sh mx/tests/test-setup.sh; do
    bash "$test" "$out/mx"
  done
  exit 0
fi
echo "$out"
