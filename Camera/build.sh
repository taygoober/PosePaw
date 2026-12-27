#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-iphoneos}" in
  iphoneos) triple=arm64-apple-ios17.0 ;;
  iphonesimulator) triple=arm64-apple-ios17.0-simulator ;;
  *) exit 2 ;;
esac
out="../build/$1"
mkdir -p "$out"
export CC="$(xcrun --sdk "$1" --find clang)"
export CGO_CFLAGS="-isysroot $(xcrun --sdk "$1" --show-sdk-path) -target $triple"
export CGO_LDFLAGS="$CGO_CFLAGS"
GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go build -mod=readonly -trimpath -buildmode=c-archive -ldflags="-s -w" -o "$out/libPoseCamera.a" .
