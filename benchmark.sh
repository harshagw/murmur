#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O -whole-module-optimization -target arm64-apple-macos14 -import-objc-header Sources/Bridge.h Sources/{Core,Audio}.swift Bench/main.swift .cache/libtinyasr.a -framework Security -liconv -Xlinker -dead_strip -o .cache/benchmark
.cache/benchmark "${1:-.cache/sample.wav}" "${2:-1}"
