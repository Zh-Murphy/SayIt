set -eu
cd "${0:A:h}/client"
export CARGO_NET_OFFLINE=true CARGO_BUILD_JOBS=14 CMAKE_BUILD_PARALLEL_LEVEL=10
export CARGO_PROFILE_RELEASE_LTO=thin CARGO_PROFILE_RELEASE_CODEGEN_UNITS=12
# For local upgrades use the agreed, fixed Mac signing identity. Test builds can explicitly opt into "-".
: "${APPLE_SIGNING_IDENTITY:?Set the approved local signing identity for this build}"
export APPLE_SIGNING_IDENTITY
sign_config=$(node -e 'process.stdout.write(JSON.stringify({bundle:{macOS:{signingIdentity:process.env.APPLE_SIGNING_IDENTITY}}}))')
node_modules/.bin/tauri build --ci --config "$sign_config" --bundles app -- --locked
