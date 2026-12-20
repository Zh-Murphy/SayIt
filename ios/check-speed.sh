#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD/Build/rime/librime-static.xcframework/macos-arm64_x86_64"
if [[ ! -f "$base/librime.a" ]]; then bash prepare-rime.sh; fi
clang -IKeyboard -I"$base/Headers" Keyboard/RimeHost.c Tests/Speed.c \
  -Wl,-force_load,"$base/librime.a" -lc++ -lz -liconv -o Build/speed
testdir=$(mktemp -d "$PWD/Build/speed.XXXXXXXX")
trap 'rm -rf "$testdir"' EXIT
Build/speed "$PWD/Keyboard/Rime" "$testdir"
