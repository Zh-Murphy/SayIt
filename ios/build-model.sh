#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
platform=${1:-iphoneos}
build="$PWD/Build/$platform"
flags=(-DCMAKE_POSITION_INDEPENDENT_CODE=ON)
if [[ $platform == iphoneos ]]; then
  flags+=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY)
elif [[ $platform == iphonesimulator ]]; then
  flags+=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES="$(uname -m)" -DCMAKE_OSX_SYSROOT=iphonesimulator -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY)
elif [[ $platform != macosx ]]; then exit 2; fi
cmake -S ../client/src-tauri/vendor/transcribe-cpp-sys -B "$build" "${flags[@]}" -DCMAKE_BUILD_TYPE=Release -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF -DTRANSCRIBE_METAL=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF
cmake --build "$build" --target transcribe --parallel 6
find "$build" -name 'libggml*.a' -o -name 'libtranscribe.a' > "$build/archives.txt"
/usr/bin/libtool -static -filelist "$build/archives.txt" -o "$build/libSayItASR.a"
lipo -info "$build/libSayItASR.a"
