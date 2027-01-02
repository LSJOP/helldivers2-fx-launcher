#!/bin/bash
set -euo pipefail
umask 077
[[ $# == 1 && -f "$1" && -x "$1" && ! -L "$1" ]] || { echo 'Usage: checks.sh <built-binary>' >&2; exit 2; }
binary="$1"
here=$(cd "$(dirname "$0")" && pwd -P)
version=$(cat "$here/VERSION")
codesign --verify --strict --test-requirement='=identifier "com.lsjop.helldivers2fx.mod.performance-hud"' "$binary"
[[ "$("$binary" --version)" == "$version" ]]
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
mkdir -p "$tmp/versions/$version"
cp "$binary" "$tmp/versions/$version/FXPerformanceHUD"
cd "$here"
python3 -IB - "$tmp" "$version" <<'PY'
from pathlib import Path
import json, subprocess, sys
root = Path(sys.argv[1])
binary = root / 'versions' / sys.argv[2] / 'FXPerformanceHUD'
def cmd(*args, data=b'', status=0):
    r = subprocess.run([binary, *args], input=data, capture_output=True, timeout=5)
    if r.returncode != status:
        raise AssertionError((args, r.returncode, status))
    return json.loads(r.stdout) if not status else None
cmd('watch', '123', status=2)
c = cmd('card')
assert c['schemaVersion'] == 1 and c['modID'] == 'fx.performance.hud'
c['options'].update(font=15, gpu=False, mode='detailed', zone='mission', opacity=0.25, x=0.5, y=0.02, scale=0.95)
legacy = dict(c['options'])
legacy.pop('zone')
(root/'old.json').write_text(json.dumps(legacy))
assert cmd('card-apply', data=json.dumps(c).encode()) == c
assert cmd('config') == c['options']
for change in [dict(schemaVersion=999), dict(modID='wrong'), dict(extra=0), dict(options={**c['options'],'font':40}),
               dict(options={**c['options'],'visible':'yes'}), dict(options={**c['options'],'path':'unsafe'}),
               dict(options={'mode':'minimal'})]:
    cmd('card-apply', data=json.dumps({**c, **change}).encode(), status=2)
    assert cmd('card') == c
cmd('card-apply', data=json.dumps(c).encode()+b' '*8193, status=2)
cmd('run','1','0','/untrusted','/untrusted', '--session=1:1:1', status=2)
assert cmd('card') == c
for mode in ['minimal','standard','detailed']:
    assert cmd('config', mode)['mode'] == mode
assert cmd('config','hide')['visible'] is False
assert cmd('config','show')['visible'] is True
assert cmd('config','reset')['mode'] == 'minimal'
settings = root/'Settings'
file = settings/'performance.json'
file.unlink()
file.symlink_to(root/'old.json')
before = (root/'old.json').read_bytes()
cmd('card',status=2)
cmd('card-apply',data=json.dumps(c).encode(),status=2)
assert (root/'old.json').read_bytes() == before
settings.rename(root/'real-settings')
settings.symlink_to(root/'real-settings', target_is_directory=True)
cmd('config','reset',status=2)
print('PASS binary: ad hoc identity, version, card round trip, invalid and oversized inputs, CLI modes, path isolation')
PY
swiftc -D HUD_STANDALONE -swift-version 6 -parse-as-library Sources/{FXLog,FXWindow,Model,Session,Standalone}.swift Checks/Checks.swift -o "$tmp/check"
"$tmp/check" "$tmp"
