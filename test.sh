#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -O -target arm64-apple-macos14 -import-objc-header Sources/Bridge.h Sources/{Core,Audio,Insert,Shortcut}.swift Tests/main.swift .cache/libtinyasr.a -framework Security -liconv -o "$work/tests"
if [[ -s .cache/sample.wav ]]; then
  afconvert -f WAVE -d LEF32@48000 -c 2 .cache/sample.wav "$work/stereo.wav"
  "$work/tests" "$work/stereo.wav"
else
  "$work/tests"
fi
swiftc -target arm64-apple-macos14 -O -whole-module-optimization -emit-object -import-objc-header Sources/Bridge.h Sources/*.swift -o "$work/Murmur.o"
