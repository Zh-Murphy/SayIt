#!/bin/zsh
set -eu
cd "${0:A:h}"
zsh prepare-model.zsh
cd client
export CARGO_NET_OFFLINE=true CARGO_BUILD_JOBS=10 CMAKE_BUILD_PARALLEL_LEVEL=6
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_CODEGEN_UNITS=12
# Avoid inheriting the build computer’s instruction set in distributed binaries.
export TRANSCRIBE_CMAKE_ARGS="-DGGML_NATIVE=OFF -DTRANSCRIBE_X86_CONSERVATIVE=ON"
export APPLE_SIGNING_IDENTITY="-"
export RUSTFLAGS="--remap-path-prefix=$HOME=/build --remap-path-prefix=$TMPDIR=/tmp"
export CFLAGS="-ffile-prefix-map=$HOME=/build"
export CXXFLAGS="$CFLAGS"
node_modules/.bin/tauri build --ci --target universal-apple-darwin --bundles app -- --locked
