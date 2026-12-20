"""Check version consistency before tagging a macOS release."""
import json, re, sys
from pathlib import Path

root = Path(__file__).resolve().parent
client = root / "client"
native = client / "src-tauri"
def load(path):
    return json.loads(path.read_text())
build = load(native / "tauri.macos.conf.json")["bundle"]["macOS"]["bundleVersion"]
tag = f"v{int(build):02d}"
version = f"{int(build)}.0.0"
checks = [
    (load(native / "tauri.conf.json")["version"], version),
    (load(client / "package.json")["version"], version),
    (load(client / "package-lock.json")["packages"][""]["version"], version),
    (re.search(r'(?m)^version = "([^"]+)"', (native / "Cargo.toml").read_text())[1], version),
    (re.search(r'name = "sayit"\nversion = "([^"]+)"', (native / "Cargo.lock").read_text())[1], version),
    (sys.argv[1] if len(sys.argv) > 1 else tag, tag),
]
for actual, expected in checks:
    if actual != expected:
        sys.exit(f"Expected {expected}, got {actual}")
for p, expected in [(client / "src/pages/Home.tsx", "macOS "+tag),
                    (client / "src/pages/About.tsx", tag+" ("),
                    (client / "src/features/update/releaseHighlights.ts", "version: '"+version+"'"),
                    (root / "README.md", "releases/download/"+tag+"/SayIt-Local-macOS-Universal-"+tag+".dmg")]:
    if expected not in p.read_text():
        sys.exit(f"Missing {expected} in {p.name}")
print(tag)
