#!/bin/bash
# Build a stand-alone renderer. Only sample data is linked into this target.
set -euo pipefail
cd "$(dirname "$0")/.."
out=.cache/MurmurProof.app/Contents
mkdir -p "$out/MacOS"
cp Info.plist "$out/"
plutil -replace CFBundleIdentifier -string local.murmur.proof "$out/Info.plist"
plutil -replace CFBundleName -string MurmurProof "$out/Info.plist"
plutil -replace CFBundleExecutable -string MurmurProof "$out/Info.plist"
swiftc -DPROOF -target arm64-apple-macos14 Sources/{Core,Insert,UI,Wave}.swift Design/main.swift -o "$out/MacOS/MurmurProof"
codesign -fs - .cache/MurmurProof.app
