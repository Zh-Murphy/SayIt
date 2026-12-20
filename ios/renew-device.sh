#!/bin/bash
# Local development build. Never remove the app or change its identifiers.
set -euo pipefail
cd "$(dirname "$0")"
if [ "$#" -ne 1 ] || ! [[ "$1" =~ ^[A-Fa-f0-9]{8}-[A-Fa-f0-9]{16}$ ]]; then
  echo '用法：bash renew-device.sh 已登记的iPhone设备UDID' >&2
  exit 2
fi
device="$1"
: "${DEVELOPMENT_TEAM:?Set your Apple team ID}"
: "${SAYIT_BASE_ID:?Set a unique application identifier}"
mkdir -p Build
xcrun devicectl device info details --device "$device" --timeout 15 | grep 'developerModeStatus: enabled' >/dev/null || {
  echo '请接入已登记的 iPhone，并确认开发者模式已开启。' >&2
  exit 3
}
bash build-model.sh iphoneos
bash prepare-rime.sh
test -s Keyboard/Rime/rime_ice.table.bin || bash build-ice.sh
test -s ../client/src-tauri/resources/SenseVoiceSmall-Q8_0.gguf || zsh ../prepare-model.zsh
python3 project.py
xcodebuild -project SayIt.xcodeproj -scheme SayIt -configuration Release -sdk iphoneos \
  -destination "platform=iOS,id=$device" -derivedDataPath "$PWD/Build/Device" \
  -allowProvisioningUpdates COMPILER_INDEX_STORE_ENABLE=NO build
app="$PWD/Build/Device/Build/Products/Release-iphoneos/SayIt.app"
codesign --verify --deep --strict "$app"
for suffix in '' '.keyboard'; do
  target="$app"
  if [ -n "$suffix" ]; then target="$app/PlugIns/SayItKeyboard.appex"; fi
  test "$(plutil -extract CFBundleIdentifier raw "$target/Info.plist")" = "${SAYIT_BASE_ID}$suffix"
  codesign -dv "$target" 2>&1 | grep -Fx "TeamIdentifier=${DEVELOPMENT_TEAM}"
  codesign -d --entitlements - "$target" 2>/dev/null | grep -F "group.${SAYIT_BASE_ID}"
done
xcrun devicectl device install app --device "$device" "$app" --timeout 150
xcrun devicectl device info apps --device "$device" --bundle-id "$SAYIT_BASE_ID" --timeout 20
