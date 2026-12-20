#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD/Build/rime/librime-static.xcframework/ios-arm64_x86_64-simulator"
if [ ! -f "$base/librime.a" ];then bash prepare-rime.sh;fi
if grep -nE 'fatalError|preconditionFailure|assertionFailure|try!' Tests/{SimulatorHost,AudioFixture}.swift; then
  echo "Unsafe fixture exit" >&2
  exit 2
fi
mkdir -p Build/Host.app
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
target=$(uname -m)-apple-ios17.0-simulator
test -s Build/iphonesimulator/libSayItASR.a || bash build-model.sh iphonesimulator
export SDKROOT="$sdk"
cat Keyboard/RimeHost.h App/ASR.h > Build/Fixture.h
sed '/^@MainActor/,$d' App/Capture.swift >Build/Buffer.swift
clang -O2 -target "$target" -isysroot "$sdk" -I"$base/Headers" -c Keyboard/RimeHost.c -o Build/simrime.o
python3 - <<'PY'
from pathlib import Path
s=Path("Keyboard/Keyboard.swift").read_text().replace("private var keys =", """var fixture:Field!
  override var textDocumentProxy:UITextDocumentProxy {fixture ?? super.textDocumentProxy}
  override var hasFullAccess:Bool {true}
  private var layoutExecutions = 0
  private var keys =""").replace("    drawn = state","    layoutExecutions += 1\n    drawn = state")
s=s.replace('UIDevice.current.playInputClick()', '()')
Path('Build/Host.swift').write_text(s+'\n'+Path('Tests/SimulatorHost.swift').read_text())
# Exercise the real WKWebView message path, replacing the hardware source in this QA copy only.
audio=Path('Keyboard/KeyAudio.swift').read_text()
audio=audio.replace("if(!navigator.mediaDevices?.getUserMedia)", "if(false)")
audio=audio.replace("stream=await navigator.mediaDevices.getUserMedia({audio:true,video:false});",
  """const track={stop(){}};
     stream={getTracks:()=>[track],getAudioTracks:()=>[track]};""")
audio=audio.replace("audioSession=navigator.audioSession;", "audioSession=null;")
audio=audio.replace("ctx=new AudioContext();", """ctx={
        sampleRate:16000,createMediaStreamSource:()=>({connect(){},disconnect(){}}),
        createScriptProcessor:()=>({connect(){},disconnect(){}}),
        async resume(){node.onaudioprocess({inputBuffer:{getChannelData:()=>new Float32Array(2048).fill(0.25)}})},
        async close(){}
      };""")
if "getUserMedia" in audio or "new AudioContext" in audio: raise SystemExit("refusing live microphone in QA")
Path('Build/QAKeyAudio.swift').write_text(audio)
p=Path('Shared/Handoff.swift').read_text()
Path('Build/Group.swift').write_text(p[:p.index('    guard let name')]+'    return URL.cachesDirectory\n  }\n'+p[p.index('  static func read'):])
PY
swiftc -target "$target" -sdk "$sdk" -O -parse-as-library -module-cache-path Build/modules -import-objc-header Build/Fixture.h -I ../client/src-tauri/vendor/transcribe-cpp-sys/include App/Offline.swift App/Phone.swift Build/QAKeyAudio.swift Shared/Direct.swift Shared/Link.swift Tests/AudioFixture.swift Build/Buffer.swift Build/iphonesimulator/libSayItASR.a -framework Accelerate Build/Host.swift Keyboard/{Trackpad,Pinyin,Layout}.swift Build/Group.swift Shared/Ice.swift Shared/Library.swift Build/simrime.o -Xlinker -force_load -Xlinker "$base/librime.a" -lz -lc++ -liconv -o Build/Host.app/Host
ditto Keyboard/Rime Build/Host.app/Rime
cp -f ../client/src-tauri/resources/{test_zh.wav,SenseVoiceSmall-Q8_0.gguf} Build/Host.app/
test ! -f Build/Fun-ASR-Nano-2512-Q8_0.gguf || cp -c -f Build/Fun-ASR-Nano-2512-Q8_0.gguf Build/Host.app/
if [ "${1:-}" = compile ];then exit 0;fi
dev=$(cat Build/simulator.id)
test -n "$dev"
xcrun simctl list devices |grep -F "SayIt Keyboard QA ($dev)"|grep Booted
for kind in chat note; do
  before=light; after=dark
  if [ "$kind" = note ];then before=dark; after=light;fi
  xcrun simctl ui "$dev" appearance "$before"
  flipped=no
  bundle="org.example.sayit.qa.$kind"
  python3 - "$bundle" <<'PY'
import sys,plistlib
plistlib.dump(dict(CFBundleDevelopmentRegion="en",CFBundleIdentifier=sys.argv[1],CFBundleShortVersionString="1.0",CFBundleVersion="1",CFBundleName="SayIt Test",CFBundleExecutable="Host",CFBundlePackageType="APPL",CFBundleSupportedPlatforms=["iPhoneSimulator"],MinimumOSVersion="17.0",UILaunchScreen={}),open("Build/Host.app/Info.plist","wb"))
PY
  codesign --force --sign - Build/Host.app
  xcrun simctl install "$dev" Build/Host.app
  container=$(xcrun simctl get_app_container "$dev" "$bundle" data)
  result="$container/Documents/result.txt"
  test ! -e "$result" || unlink "$result"
  xcrun simctl launch --terminate-running-process --stdout="$PWD/Build/$kind.out" --stderr="$PWD/Build/$kind.err" "$dev" "$bundle"
  trap 'xcrun simctl terminate "$dev" "$bundle" >/dev/null 2>&1 || true' EXIT
  for i in {1..180};do
    sleep 0.5
    if test -f "$result" && grep -q '^system$' "$result" && ! test -f Build/system.png; then
      xcrun simctl io "$dev" screenshot "$PWD/Build/system.png"
    fi
    if test -f "$result" && grep -qx empty "$result" && ! test -f "Build/$before-empty.png";then
      xcrun simctl io "$dev" screenshot "$PWD/Build/$before-empty.png"
    fi
    if test "$flipped" = no && test -f "$result" && grep -qx appearance "$result";then
      xcrun simctl io "$dev" screenshot "$PWD/Build/$before.png"
      xcrun simctl ui "$dev" appearance "$after"
      flipped=yes
    fi
    if test -f "$result" && grep -qE 'PASS|FAIL|Missing' "$result"; then break; fi
  done
  cat "$result"
  xcrun simctl io "$dev" screenshot "$PWD/Build/$kind.png"
  xcrun simctl terminate "$dev" "$bundle" || true
  trap - EXIT
  grep -q PASS "$result"
done
