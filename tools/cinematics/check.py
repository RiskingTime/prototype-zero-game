"""Check source pins and list the actual Godot 4.7 PCK v4 directory."""
import hashlib
import json
from pathlib import Path
import struct
import sys


def inspect(path, pins):
    with path.open('rb') as f:
        def read(fmt):
            return struct.unpack(fmt, f.read(struct.calcsize(fmt)))

        magic, version, major, minor, patch, flags, base, directory = read('<4s5I2Q')
        if magic != b'GDPC' or version != 4 or flags & 1:
            raise ValueError('Expected unencrypted Godot PCK v4')
        f.seek(directory)
        entries = {}
        for _ in range(read('<I')[0]):
            name = f.read(read('<I')[0]).rstrip(b'\0').decode()
            offset, size, digest, entry_flags = read('<QQ16sI')
            print(path, name, size)
            if name in entries or name.lower().endswith(('.ogv', '.ogv.remap', '.ogv.import')):
                raise ValueError(name)
            entries[name] = (base + offset, size)
        if {n for n in entries if n.lower().endswith('.pzpack')} != pins.keys():
            raise ValueError('Incorrect pack inventory')
        for name, pin in pins.items():
            offset, size = entries[name]
            f.seek(offset)
            verify(f.read(size), pin)


def verify(data, pin):
    if len(data) != pin['bytes'] or hashlib.sha256(data).hexdigest() != pin['sha256']:
        raise ValueError(pin['id'])


def main():
    here = Path(__file__).resolve().parent
    rows = json.loads((here / 'manifest.json').read_text())
    if [row['id'] for row in rows] != ['opening', 'found']:
        raise ValueError('Unexpected pack IDs')
    pins = {}
    for row in rows:
        if type(row['version']) is not int or row['version'] != 1:
            raise ValueError('Unsupported version')
        name = 'assets/cinematics/' + row['id'] + '.pzpack'
        verify((here.parents[1] / 'godot' / name).read_bytes(), row)
        pins[name] = row
    for arg in sys.argv[1:]:
        inspect(Path(arg), pins)
    print('Cinematic manifest verified')


if __name__ == '__main__':
    main()
