#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD/Build/rime/librime-static.xcframework/macos-arm64_x86_64"
test -f "$base/librime.a" || bash prepare-rime.sh
temp=$(mktemp -d "$PWD/Build/IceTest.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
export TEST_ROOT="$temp"
python3 - <<'PY'
import os,pathlib,base64,json
root=pathlib.Path(os.environ['TEST_ROOT'])
s=pathlib.Path("Shared/Handoff.swift").read_text().split('struct Command')[0]
s=s[:s.index('    guard let name')]+'    return URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_ROOT"]!)\n  }\n'+s[s.index('  static func read'):]
s+='\nfunc romanization(_ s:String)->String {s}\n'
(root/'Group.swift').write_text(s)
p=pathlib.Path("Keyboard/Pinyin.swift").read_text().replace('URL.applicationSupportDirectory.appendingPathComponent("Pinyin")','Group.url!.appendingPathComponent("user")').replace('Bundle.main.resourceURL?.appendingPathComponent("Rime")','Optional(URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Keyboard/Rime"))')
(root/'Pinyin.swift').write_text(p)
(root/"Library").mkdir()
source=os.getenv('ICE_TEST_DATA')
if source: (root/'Library/ice-seed-v12').write_bytes(pathlib.Path(source).read_bytes())
else:
 raw='# Rime user dictionary\n#@/db_name\trime_ice\n#@/db_type\tuserdb\n#@/tick\t3\n#@/user_id\tfixture\nni hao \t你好\tc=3 d=0.5 t=3\n'.encode()
 (root/'Library/ice-seed-v12').write_text(json.dumps({'snapshots':[base64.b64encode(raw).decode()],'phrases':['测试词\\tceshi\\t9'.replace('\\t','\t')]}))
PY
clang -IKeyboard -I"$base/Headers" -c Keyboard/RimeHost.c -o "$temp/rime.o"
swiftc -module-cache-path Build/tmp-modules -import-objc-header Keyboard/RimeHost.h Shared/Ice.swift "$temp/Group.swift" "$temp/Pinyin.swift" Tests/IceCheck.swift "$temp/rime.o" -Xlinker -force_load -Xlinker "$base/librime.a" -lc++ -lz -liconv -o "$temp/check"
"$temp/check"
