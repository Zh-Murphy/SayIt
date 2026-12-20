#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p Build
temp=$(mktemp -d "$PWD/Build/TestDirect.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
export TEST_ROOT="$temp"
python3 - <<'PY'
import os,pathlib
root=pathlib.Path(os.environ['TEST_ROOT'])
s=pathlib.Path("Shared/Handoff.swift").read_text().split('struct Command')[0]
s=s[:s.index('    guard let name')]+'    return URL(fileURLWithPath:ProcessInfo.processInfo.environment["TEST_ROOT"]!)\n  }\n'+s[s.index('  static func read'):]
(root/'Group.swift').write_text(s)
PY
swiftc -module-cache-path Build/tmp-modules Shared/Library.swift Shared/Link.swift Shared/Direct.swift "$temp/Group.swift" Tests/DirectCheck.swift -o "$temp/direct-test"
"$temp/direct-test"
