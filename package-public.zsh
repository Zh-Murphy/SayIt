#!/bin/zsh
set -eu
cd "${0:A:h}"
tag=$(python3 check-release.py)
mkdir -p release
disk="$PWD/release/SayIt-Local-macOS-Universal-$tag.dmg"
[[ ! -e "$disk" ]] || { echo "Existing release: $disk" >&2; exit 1; }
tmp=$(mktemp -d "$PWD/release/staging.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/SayIt Local.app"
ditto --norsrc --noextattr "client/src-tauri/target/universal-apple-darwin/release/bundle/macos/SayIt Local.app" "$app"
bin="$app/Contents/MacOS/sayit"
lipo "$bin" -verify_arch arm64 x86_64
[[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" == "$((10#${tag#v}))" ]]
[[ "$(codesign -dv --verbose=4 "$app" 2>&1)" == *"Signature=adhoc"* ]]
codesign --verify --deep --strict "$app"
if LC_ALL=C grep -aEq '/Users/|/private/var/folders/|BEGIN .*PRIVATE KEY' "$bin"; then
  echo 'Private path or key detected' >&2
  exit 1
fi
ln -s /Applications "$tmp/Applications"
mkdir "$tmp/licenses"
cp LICENSE NOTICE.md "$tmp/"
cp licenses/*.txt "$tmp/licenses/"
cp client/src-tauri/vendor/transcribe-cpp-sys/LICENSE "$tmp/licenses/transcribe.cpp.txt"
cp client/src-tauri/vendor/transcribe-cpp-sys/ggml/LICENSE "$tmp/licenses/ggml.txt"
cp client/src-tauri/vendor/tray-icon/LICENSE-{MIT,APACHE} "$tmp/licenses/"
printf 'SayIt Local %s · Murphy\nhttps://github.com/Zh-Murphy/SayIt/releases/tag/%s\nhttps://github.com/Zh-Murphy/SayIt/tree/%s\n' "$tag" "$tag" "$tag" > "$tmp/Source.txt"
hdiutil create -quiet -srcfolder "$tmp" -volname "SayIt Local $tag" -format UDZO -fs HFS+ "$disk"
hdiutil verify "$disk"
