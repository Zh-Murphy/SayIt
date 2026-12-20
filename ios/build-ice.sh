#!/bin/bash
# Build all nine mobile schemes from the pinned upstream distribution.
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD/Build/rime/librime-static.xcframework/macos-arm64_x86_64"
[[ -f "$base/librime.a" ]] || bash prepare-rime.sh
fetch() {
  local name="$1" url="$2" digest="$3"
  test -s "Build/$name.tar.gz" || curl -fLsS --max-time 180 "$url" -o "Build/$name.tar.gz"
  echo "$digest  Build/$name.tar.gz" | shasum -a 256 -c -
  mkdir -p "Build/$name"
  tar xzf "Build/$name.tar.gz" --strip-components 1 -C "Build/$name"
}
fetch ice https://codeload.github.com/iDvel/rime-ice/tar.gz/a324536f15d62f0f46315c4ee93f58d01d294342 ddcac42009c808af9dd9e193bf3857729c4bce07824a102527df218265280b15
fetch opencc https://codeload.github.com/BYVoid/OpenCC/tar.gz/refs/tags/ver.1.1.9 ad4bcd8d87219a240a236d4a55c9decd2132a9436697d2882ead85c8939b0a99
temp=$(mktemp -d "$PWD/Build/Deploy.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/user" "$temp/bin"
clang -IKeyboard -I"$base/Headers" Keyboard/RimeHost.c Tests/RimeCheck.c \
  -Wl,-force_load,"$base/librime.a" -lc++ -lz -liconv -o Build/ice-deploy
Build/ice-deploy "$PWD/Build/ice" "$temp/user" "$temp/bin" 1
for file in default.yaml rime_ice.{schema.yaml,table.bin,prism.bin,reverse.bin}; do
  test -s "$temp/bin/$file"
done
mkdir -p Keyboard/Rime/en_dicts
cp "$temp/bin/"{rime_ice,radical_pinyin,melt_eng}.* "$temp/bin/default.yaml" Keyboard/Rime/
sed -i '' '/^  - schema: t9$/d; /^  - schema: double_pinyin/d' Keyboard/Rime/default.yaml
cp -R Build/ice/{lua,opencc,custom_phrase.txt} Keyboard/Rime/
cp Build/ice/en_dicts/cn_en.txt Keyboard/Rime/en_dicts/
cp Build/opencc/LICENSE Keyboard/Rime/OpenCC-LICENSE.txt
cp Build/opencc/data/dictionary/ST{Characters,Phrases}.txt Keyboard/Rime/opencc/
sed 's/ocd2"/text"/g; s/\.text"/.txt"/g' Build/opencc/data/config/s2t.json > Keyboard/Rime/opencc/s2t.json
du -sh Keyboard/Rime
