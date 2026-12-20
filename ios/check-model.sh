#!/bin/bash
set -eu
cd "$(dirname "$0")"
root=../client/src-tauri
swiftc -module-cache-path Build/modules -O -I "$root/vendor/transcribe-cpp-sys/include" -import-objc-header App/ASR.h App/Offline.swift Tests/VoiceCheck.swift Build/macosx/libSayItASR.a -lc++ -framework Accelerate -o Build/voice-test
Build/voice-test "$root/resources/test_zh.wav" "${1:-$root/resources/SenseVoiceSmall-Q8_0.gguf}"
