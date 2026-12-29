#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out=".cache/MurmurDesign.app/Contents"
mkdir -p "$out/MacOS"
cp Info.plist "$out/"
plutil -replace CFBundleIdentifier -string local.murmur.design "$out/Info.plist"
plutil -replace CFBundleName -string MurmurDesign "$out/Info.plist"
plutil -replace CFBundleExecutable -string MurmurDesign "$out/Info.plist"
plutil -replace LSUIElement -bool NO "$out/Info.plist"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp Sources/{UI,Wave}.swift Design/main.swift "$work"
if [[ ${1:-} == --reduced ]]; then
  sed -i '' -E 's/^([ ]*)@Environment.*accessibilityReduceMotion.*$/\1private let reduced = true/; s/reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion/reduce = true/' "$work"/{UI,Wave}.swift
  sed -i '' '/w.title =/a\
    w.appearance = NSAppearance(named:.aqua)
  ' "$work/main.swift"
fi
swiftc -target arm64-apple-macos14 Sources/{Core,Insert}.swift "$work"/{UI,Wave,main}.swift -o "$out/MacOS/MurmurDesign"
codesign -fs - .cache/MurmurDesign.app
