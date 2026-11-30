#!/bin/bash
# Membangun TwinChat.app (universal: Apple Silicon + Intel) ke build/mac.
# Hanya butuh Xcode command line tools.  Pakai: ./build.sh
set -euo pipefail

cd "$(dirname "$0")"

ver="$(tr -d '[:space:]' < VERSION)"
out="build/mac"
app="$out/TwinChat.app"
sdk="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$out"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out" build/tools

echo "== ikon"
xcrun --sdk macosx swiftc -O -swift-version 5 -sdk "$sdk" -target arm64-apple-macos14.0 \
  tools/genicon.swift -o build/tools/genicon
./build/tools/genicon build/icon.png

echo "== kompilasi"
for arch in arm64 x86_64; do
  echo "   $arch"
  xcrun --sdk macosx swiftc -O -swift-version 5 -sdk "$sdk" -target "$arch-apple-macos14.0" \
    macos/Sources/*.swift -o "$out/TwinChat-$arch"
done
lipo -create -output "$app/Contents/MacOS/TwinChat" "$out/TwinChat-arm64" "$out/TwinChat-x86_64"
rm -f "$out/TwinChat-arm64" "$out/TwinChat-x86_64"

sed "s/@VERSION@/$ver/g" macos/Info.plist > "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"

iconset="$out/TwinChat.iconset"
mkdir -p "$iconset"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" build/icon.png --out "$iconset/icon_${s}x${s}.png" > /dev/null
  sips -z "$((s * 2))" "$((s * 2))" build/icon.png --out "$iconset/icon_${s}x${s}@2x.png" > /dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/TwinChat.icns"
rm -rf "$iconset"

# Tanpa Apple Developer ID: tanda tangan ad-hoc supaya Apple Silicon mau menjalankan.
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"

echo "== selesai"
echo "   $app"
du -sh "$app"
