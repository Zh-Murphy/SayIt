#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Build/rime
artifact=Build/rime-static.zip
if [[ ! -f "$artifact" ]]; then
  curl -fsSL --max-time 180 'https://github.com/ghostflyby/librime-xcframework/releases/download/1.18.0-pack.0.0.0/librime-static.xcframework.zip' -o "$artifact"
fi
echo '9abea526a506ca343bdd46faef76af7cd5281f545232057596b0b094e1486194  Build/rime-static.zip' | shasum -a 256 -c -
unzip -oq "$artifact" -d Build/rime
