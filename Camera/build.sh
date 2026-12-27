#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${1:-iphoneos}"
case "$sdk" in
  iphoneos) triple=arm64-apple-ios17.0 ;;
  iphonesimulator) triple=arm64-apple-ios17.0-simulator ;;
  *) exit 2 ;;
esac
out="../build/$sdk"
mkdir -p "$out"
export CC="$(xcrun --sdk "$sdk" --find clang)"
export CGO_CFLAGS="-isysroot $(xcrun --sdk "$sdk" --show-sdk-path) -target $triple"
export CGO_LDFLAGS="$CGO_CFLAGS"
GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go build -mod=readonly -trimpath -buildmode=c-archive -ldflags="-s -w" -o "$out/libPoseCamera.a" .
