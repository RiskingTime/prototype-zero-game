#!/usr/bin/env bash
# Stage in a disposable project. Ordinary project settings and presets never change.
set -euo pipefail
: "${GITHUB_SHA:?}" "${GODOT_VERSION:?}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
out="$PWD/build/ford-developer"
mkdir -p "$out"
cp -a godot/. "$stage/"
python3 - "$stage" <<'PY'
from pathlib import Path
import sys
stage = Path(sys.argv[1])
project = stage / "project.godot"
text = project.read_text()
assert text.count('run/main_scene="res://scenes/opening_screen.tscn"') == 1
project.write_text(text.replace('run/main_scene="res://scenes/opening_screen.tscn"',
    'run/main_scene="res://dev/private_playtest.tscn"\nconfig/ford_artwork_sha256="b084b97a2f0e018e7c16f9eec66748fb2b20debd0bdc145822d0e5a55f4d0c27"\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="PrototypeZero-Ford-Developer"'))
presets = stage / "export_presets.cfg"
text = presets.read_text()
assert 'exclude_filter="*.ogv,dev/*,tests/ford_direct*"' in text
presets.write_text(text.replace('exclude_filter="*.ogv,dev/*,tests/ford_direct*"',
    'exclude_filter="*.ogv,tests/*,dev/ford_direct.gd"',1))
PY

# The disposable project is the only target. The original grid and source PNG
# stay out of the developer staging operation.
touch "$stage/.ford-staging"
godot --headless --path "$stage" --script res://dev/ford_one_crossing.gd
rm "$stage/.ford-staging"
python3 - "$stage" <<'VERIFY'
from pathlib import Path
import sys, json
p = Path("data/ford/enc_001.json")
src = json.loads((Path("godot") / p).read_text())
staged = json.loads((Path(sys.argv[1]) / p).read_text())
assert src["grid"]["crossings"] == ["D8","H8"]
src["grid"]["rows"][7] = "~~~~~~~=~~~~~~~~~"
src["grid"]["battle_map_rows"][7] = ".......#........."
src["grid"]["crossings"] = ["H8"]
assert staged == src, "Only the single crossing may differ"
VERIFY
godot --headless --path "$stage" --editor --import
name=Play-Wolves-at-the-Ford
godot --headless --path "$stage" --export-release "Windows Desktop" "$out/$name.exe"
test -s "$out/$name.exe"
test -s "$out/$name.pck"
python3 tools/cinematics/check.py "$out/$name.pck"
python3 - "$out/$name.pck" <<'PY'
import struct, sys
from pathlib import Path
def paths(file):
    with open(file,'rb') as f:
        assert f.read(4) == b'GDPC'
        f.seek(32)
        f.seek(struct.unpack('<Q',f.read(8))[0])
        for _ in range(struct.unpack('<I',f.read(4))[0]):
            n = struct.unpack('<I',f.read(4))[0]
            yield f.read(n).rstrip(b'\0').decode().removeprefix('res://')
            f.seek(36,1)
for path in [Path('build/windows/PrototypeZero.pck'),Path('build/itch/index.pck')]:
    assert not any(p.startswith('dev/') for p in paths(path)), path
entries = set(paths(sys.argv[1]))
for expected in ['dev/private_playtest.tscn','dev/ford_direct_overlay.gd','scenes/ford_session.tscn']:
    assert any(p == expected or p == expected+'.remap' for p in entries), expected
assert not any(p.startswith('tests/') for p in entries)
PY
printf 'Prototype Zero | Ford developer playtest\nGit commit: %s\nGodot version: %s\nIllustrated developer variant H8 | Ford.png required\n' "$GITHUB_SHA" "$GODOT_VERSION" > "$out/BUILD.txt"
cat > "$out/README-PLAYTEST.md" <<'NOTE'
Extract the entire ZIP. Double-click Play-Wolves-at-the-Ford.exe.
Keep all five files together in one folder, including Ford.png, BUILD.txt and this README. This playtest uses a disposable expedition.
Click a reachable cell to move or a legal target to attack. Space ends your turn.
Use the wheel to zoom, middle drag to pan, right click to reset.
V toggles Clean View. I toggles inspection. R restarts. Exit Ford closes the game.
F centres the camera. Move with the arrow keys to inspect the field.
The single crossing is H8. D8 and N8 are deep water.
The encounter stops at its result. Only Tovan has directional idle artwork.
The protagonist, Mara, Bracken and three wolves use temporary markers.
NOTE
