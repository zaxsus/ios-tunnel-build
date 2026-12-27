#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${1:-iphonesimulator}"
case "$sdk" in
  iphoneos) triple=arm64-apple-ios26.0 ;;
  iphonesimulator) triple="$(uname -m)-apple-ios26.0-simulator" ;;
  *) exit 2 ;;
esac
out="$PWD/Build/$sdk"
mkdir -p "$out"
(
  cd Core
  export GOOS=ios GOARCH=arm64 CGO_ENABLED=1
  if [[ "$triple" == x86_64-* ]]; then export GOARCH=amd64; fi
  export CC="$(xcrun --sdk "$sdk" -f clang)"
  export SDKROOT="$(xcrun --sdk "$sdk" --show-sdk-path)"
  export CGO_CFLAGS="-target $triple -isysroot $SDKROOT"
  export CGO_LDFLAGS="$CGO_CFLAGS"
  python3 overlay.py
  go build -modfile=../Build/ios.mod -mod=readonly -trimpath -buildmode=c-archive -ldflags="-s -w" -o "$out/libhellobpn.a" .
)
xcodegen generate
