#!/bin/bash
# Membangun TwinChat.exe untuk Windows dari macOS. Tanpa cgo, tanpa Wine.
set -euo pipefail

cd "$(dirname "$0")/windows"
out="../build/win"
mkdir -p "$out"

for arch in amd64 arm64; do
  echo "== windows/$arch"
  GOOS=windows GOARCH="$arch" CGO_ENABLED=0 \
    go build -trimpath -ldflags "-s -w -H=windowsgui" \
    -o "$out/TwinChat-$arch.exe" .
done

cp "$out/TwinChat-amd64.exe" "$out/TwinChat.exe"
echo "== selesai"
ls -lh "$out"
