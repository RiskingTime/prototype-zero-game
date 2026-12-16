"""Build validated local packs with Python 3.10+, Pillow and ffprobe."""
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys
import zipfile

from PIL import Image

FIELDS = {'flame': {'size', 'fps'}, 'light': {'radius', 'strength'},
          'embers': {'count', 'rise', 'wind'}, 'smoke': {'rise', 'wind'}, 'chimney': set()}


def check(ok, message):
    if not ok:
        raise ValueError(message)


def keys(row, required, optional=frozenset()):
    check(isinstance(row, dict) and required <= row.keys() <= required | optional, 'fields')


def number(value):
    check(type(value) in (int, float) and math.isfinite(value), 'number')
    return value


def effect(fx, files):
    check(isinstance(fx, dict) and isinstance(fx.get('type'), str) and fx['type'] in FIELDS, 'effect')
    kind = fx['type']
    keys(fx, {'type', 'x', 'y'} | FIELDS[kind], {'variant'} if kind == 'smoke' else set())
    check(fx.get('variant', 'camp') in ('camp', 'MG09'), 'smoke variant')
    check(0 <= number(fx['x']) < 1280 and 0 <= number(fx['y']) < 720, 'anchor')
    for field in FIELDS[kind]:
        check(number(fx[field]) > 0 or field == 'wind', field)
    if kind == 'embers':
        check(int(fx['count']) == fx['count'] <= 100, 'count')
    if kind == 'light':
        check(fx['strength'] <= 1, 'strength')
    if kind == 'flame':
        files.add('flame.png')


def validate(shots):
    check(isinstance(shots, list) and shots, 'timeline')
    files = {'cues.json'}
    end = 0
    for s in shots:
        keys(s, {'image', 'start', 'duration', 'fade_in', 'fade_out', 'cues'},
             {'scene', 'title', 'effects', 'ambience_only'})
        for k in ('scene', 'title'):
            check(isinstance(s.get(k, ''), str), k)
        check(type(s.get('ambience_only', False)) is bool, 'ambience_only')
        name = s['image']
        check(isinstance(name, str) and name.endswith('.webp') and
              not set(name.split('/')) & {'', '.', '..'} and ':' not in name and '\\' not in name, 'image')
        files.add(name)
        check(abs(number(s['start']) - end) < .001 and s['start'] >= 0, 'continuity')
        check(min(number(s['fade_in']), number(s['fade_out'])) > 0 and
              s['fade_in'] + s['fade_out'] <= number(s['duration']), 'fades')
        end = number(s['start'] + s['duration'])
        last = s['start']
        check(isinstance(s['cues'], list) and isinstance(s.get('effects', []), list), 'arrays')
        for c in s['cues']:
            keys(c, {'start', 'end', 'text'})
            check(last <= number(c['start']) < number(c['end']) <= end and
                  isinstance(c['text'], str) and c['text'].strip(), 'caption')
            last = c['end']
        for fx in s.get('effects', []):
            effect(fx, files)
    return files, end


def build(src, dst):
    files, end = validate(json.loads((src / 'cues.json').read_bytes()))
    if (src / 'mix.ogg').exists():
        files.add('mix.ogg')
    for name in files:
        path = src / name
        check(path.is_file() and path.resolve().is_relative_to(src.resolve()), name)
        if name == 'mix.ogg':
            info = json.loads(subprocess.check_output([
                'ffprobe', '-v', 'error', '-show_entries', 'stream=codec_name,duration',
                '-of', 'json', path]))['streams']
            check(len(info) == 1 and info[0]['codec_name'] == 'vorbis' and
                  abs(float(info[0]['duration']) - end) <= .25 and
                  path.read_bytes().startswith(b'OggS'), 'Vorbis duration or format')
        elif name != 'cues.json':
            with Image.open(path) as im:
                if name == 'flame.png':
                    check(im.format == 'PNG' and im.size == (512, 64), name)
                else:
                    check(im.format == 'WEBP' and im.width == 1280 and im.height >= 720, name)
                im.load()
    tmp = dst.with_suffix('.tmp')
    with zipfile.ZipFile(tmp, 'w') as z:
        for name in sorted(files):
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            z.writestr(entry, (src / name).read_bytes())
    tmp.replace(dst)
    print(dst, end, dst.stat().st_size, hashlib.sha256(dst.read_bytes()).hexdigest())


if __name__ == '__main__':
    build(*map(Path, sys.argv[1:]))
