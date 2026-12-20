#!/bin/zsh
set -eu
cd "${0:A:h}/client/src-tauri/resources"
file=SenseVoiceSmall-Q8_0.gguf
digest=6c759ee4c9748c9b3f7a5a60ca74f0f7e685fb9d45d1378fce7cfd62f59adf29
verify_model() {
  printf '%s  %s\n' "$digest" "$1" | shasum -a 256 -c -
}
if [[ ! -e "$file" ]]; then
  tmp=$(mktemp .model.XXXXXXXX)
  trap 'rm -f "$tmp"' EXIT
  curl -fL --retry 3 "https://huggingface.co/cswk/sayit-asr-gguf/resolve/main/$file?download=true" -o "$tmp"
  verify_model "$tmp"
  mv -n "$tmp" "$file"
fi
verify_model "$file"
