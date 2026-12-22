#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
sources=(Sources/MediaCore/*.swift)
flags=(-module-name MediaCore -parse-as-library -swift-version 6 -D KATER_IOS15 -whole-module-optimization)
xcrun swiftc "${flags[@]}" -target arm64-apple-ios15.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -emit-object "${sources[@]}" -o "$work/MediaCore.o"
xcrun swiftc "${flags[@]}" "${sources[@]}" Tests/Compatibility/MediaCore15.swift -o "$work/core-check"
"$work/core-check"
