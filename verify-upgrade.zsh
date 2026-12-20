#!/bin/zsh
set -eu
current='/Applications/SayIt Local.app'
candidate="${1:?Specify the candidate .app path}"
for item in "$current" "$candidate"; do
  [[ "$(plutil -extract CFBundleIdentifier raw "$item/Contents/Info.plist")" == local.sayit.intel.offline ]] || exit 2
  codesign --verify --deep --strict "$item"
done
old_rule=$(codesign -d -r- "$current" 2>&1 | sed -n 's/^#\{0,1\} *designated => //p')
[[ -n "$old_rule" ]] || exit 3
if ! codesign --verify --strict -R="$old_rule" "$candidate"; then
  echo "签名身份有变化，现有授权可能无法沿用。当前应用与系统权限均未修改。" >&2
  exit 4
fi
echo "通过现有应用的签名要求"
