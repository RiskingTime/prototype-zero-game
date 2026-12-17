"""Prepare Where They Found You from the original Found folder and the live OGV."""
import json
from pathlib import Path
import subprocess
import sys

from PIL import Image, ImageOps

source, video, dest = map(Path, sys.argv[1:])
dest.mkdir(parents=True, exist_ok=True)
shots = json.loads((source / 'Sequence.json').read_text(encoding='utf8'))
subs = iter((source / 'English.srt').read_text(encoding='utf-8-sig').strip().split('\n\n'))


def timestamp(s):
    h, m, seconds = s.replace(',', '.').split(':')
    return int(h) * 3600 + int(m) * 60 + float(seconds)


timeline = []
for row in shots:
    shot = {k: row[k] for k in ('scene', 'start', 'duration', 'fade_in', 'fade_out', 'cues')}
    shot['image'] = row['scene'] + '.webp'
    for cue in shot['cues']:
        _, times, caption = next(subs).split('\n', 2)
        if (' '.join(caption.split()) != ' '.join(cue['text'].split()) or
                any(abs(timestamp(t) - cue[k]) > .001 for t, k in
                    zip(times.split(' --> '), ('start', 'end'), strict=True))):
            raise ValueError(caption)
        cue['text'] = caption
    with Image.open(source / row['art']) as im:
        ImageOps.fit(im.convert('RGB'), (1280, 720), Image.Resampling.LANCZOS).save(
            dest / shot['image'], quality=84, method=6)
    timeline.append(shot)
if next(subs, None) is not None:
    raise ValueError('Extra subtitle')
(dest / 'cues.json').write_bytes(json.dumps(timeline, ensure_ascii=False, indent=2).encode())
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', video, '-map', '0:a:0',
                '-map_metadata', '-1', '-c:a', 'copy', '-fflags', '+bitexact', dest / 'mix.ogg'],
               check=True)
