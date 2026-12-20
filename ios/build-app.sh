#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Build
if [[ ! -f Build/iphoneos/libSayItASR.a ]]; then bash build-model.sh iphoneos; fi
bash prepare-rime.sh
test -s Keyboard/Rime/rime_ice.table.bin || bash build-ice.sh
test -s ../client/src-tauri/resources/SenseVoiceSmall-Q8_0.gguf || zsh ../prepare-model.zsh
python3 project.py
xcodebuild -project SayIt.xcodeproj -scheme SayIt -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$PWD/Build/Derived" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build
