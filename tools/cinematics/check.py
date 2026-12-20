"""Check source pins and list the actual Godot 4.7 PCK v4 directory."""
import hashlib
import json
from pathlib import Path
import struct
import sys


# The original films are source masters, not runtime assets. Verify both before
# measuring or packaging a build; they must remain excluded from exported PCKs.
MASTER_PINS = {
    "Between-Two-Silences-B.ogv": (56868509, "17c21d323148d971a156b02041aee2daba7f78732585e2f176b03f4b575735d9"),
    "Where-They-Found-You.ogv": (37312466, "4312a49326463a4bb1c19b0636d3d31615d7bbbfaf412ef00e1213a6341d2b2a"),
}


def verify_masters(directory):
    for name, (size, digest) in MASTER_PINS.items():
        path = directory / name
        if path.stat().st_size != size:
            raise ValueError(f"Original cinematic master size mismatch: {name}")
        sha = hashlib.sha256()
        with path.open('rb') as source:
            for block in iter(lambda: source.read(1024 * 1024), b''):
                sha.update(block)
        if sha.hexdigest() != digest:
            raise ValueError(f"Original cinematic master SHA-256 mismatch: {name}")
        print(f"Original cinematic master verified: {name} ({size} bytes, {digest})")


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
    verify_masters(here.parents[1] / 'godot' / 'assets' / 'cinematics')
    rows = json.loads((here / 'manifest.json').read_text())
    if [row['id'] for row in rows] != ['opening', 'found', 'mg09']:
        raise ValueError('Unexpected pack IDs')
    pins = {}
    for row in rows:
        if type(row['version']) is not int or row['version'] != 1:
            raise ValueError('Unsupported version')
        pack_id = 'MG09' if row['id'] == 'mg09' else row['id']
        name = 'assets/cinematics/' + pack_id + '.pzpack'
        verify((here.parents[1] / 'godot' / name).read_bytes(), row)
        pins[name] = row
    for arg in sys.argv[1:]:
        inspect(Path(arg), pins)
    print('Cinematic manifest verified')


if __name__ == '__main__':
    main()
