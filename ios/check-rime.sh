#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD/Build/rime/librime-static.xcframework/macos-arm64_x86_64"
if [[ ! -f "$base/librime.a" ]]; then bash prepare-rime.sh; fi
clang -IKeyboard -I"$base/Headers" Keyboard/RimeHost.c Tests/RimeCheck.c \
  -Wl,-force_load,"$base/librime.a" -lc++ -lz -liconv -o Build/check-rime
testdir=$(mktemp -d "$PWD/Build/check-rime.XXXXXXXX")
trap 'rm -rf "$testdir"' EXIT
Build/check-rime "$PWD/Keyboard/Rime" "$testdir" "$PWD/Keyboard/Rime" 0
