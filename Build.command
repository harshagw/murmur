#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .cache
fetch() {
  if [[ ! -s ".cache/$1" ]]; then
    echo "Downloading $1"
    curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' -o ".cache/$1.part" "$2"
    mv ".cache/$1.part" ".cache/$1"
  fi
}
fetch libtinyasr.a https://raw.githubusercontent.com/cayde-6/TinyASRSwift/184239067f25fedb0a1b0f855debcf0c08d1d073/Vendor/CTinyASR.xcframework/macos-arm64_x86_64/libtinyasr-mac.a
for file in en-ru-uk.tzf.gz silero_vad.onnx.gz; do
  fetch "$file" "https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models/$file"
done
shasum -a 256 -c SHA256SUMS
work=$(mktemp -d .cache/build.XXXXXX)
trap 'rm -rf "$work"' EXIT
dest="$work/Murmur.app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources"
cp Info.plist "$dest"
cp LICENSE PRIVACY.md Murmur.icns Prompts/cleanup.txt "$dest/Resources/"
cp -R Notices "$dest/Resources/"
gzip -dc .cache/en-ru-uk.tzf.gz > "$dest/Resources/english.tzf"
gzip -dc .cache/silero_vad.onnx.gz > "$dest/Resources/silero_vad.onnx"
echo 'Compiling Murmur for Apple Silicon…'
swiftc -O -whole-module-optimization -target arm64-apple-macos14 -import-objc-header Sources/Bridge.h Sources/*.swift .cache/libtinyasr.a -framework Security -liconv -Xlinker -dead_strip -o "$dest/MacOS/Murmur"
codesign --force --sign "${MURMUR_SIGN_IDENTITY:--}" "$work/Murmur.app"
codesign --verify --strict "$work/Murmur.app"
output="$PWD/Murmur.app"
if [[ "${1:-}" == --stage ]]; then
  mkdir -p Release
  output="$PWD/Release/Murmur.app"
fi
if [[ -d "$output" ]]; then mv "$output" "$work/previous.app"; fi
if ! mv "$work/Murmur.app" "$output"; then
  if [[ -d "$work/previous.app" ]]; then mv "$work/previous.app" "$output"; fi
  exit 1
fi
echo "Ready: $output"
if [[ "${1:-}" != --no-launch && "${1:-}" != --stage ]]; then open "$output"; fi
