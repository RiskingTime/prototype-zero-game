from unittest.mock import patch
import hashlib,json,struct,unittest,zipfile,tempfile,shutil
from pathlib import Path
from stage import stage,listfiles
from verify import inspect,verify_bundle
BASE=[('project.binary',b'ECFG'),('scenes/opening_screen.tscn',b'scene'),('scenes/ford_session.tscn',b'grid'),('data/ford/enc_001.json',b'{}')]
def pack(files=BASE):
    buf=b''
    index=struct.pack('<I',len(files))
    for name,payload in files:
        raw=name.encode()
        index+=struct.pack('<I',len(raw))+raw+struct.pack('<QQ16sI',len(buf),len(payload),hashlib.md5(payload,usedforsecurity=False).digest(),0)
        buf+=payload
    return struct.pack('<4s5I2Q',b'GDPC',4,4,7,2,2,96,96+len(buf)).ljust(96,b'\0')+buf+index
class Checks(unittest.TestCase):
    def test_pack(self):
        self.assertEqual(len(inspect(pack(),'campaign')),4)
        self.assertRaises(ValueError,inspect,pack(),'developer')
        self.assertRaises(ValueError,inspect,pack(BASE[:-1]),'campaign')
        self.assertRaises(ValueError,inspect,pack()+b'junk','campaign')
    def test_members(self):
        for name,data in [('Ford.png',b'x'),('nested/movie.pzpack',b'x'),('../outside',b'x'),('project.binary',b'x'),('.godot/imported/cache.fontdata',b'x'),('scenes/opening_screen.tscn.remap',b'path="res://.godot/exported/orphan.scn"'),('scenes/opening_screen.tscn.remap',b'path="res://Ford.png"'),('dev/private_playtest.tscn',b'x')]:
            with self.subTest(name=name):
                self.assertRaises(ValueError,inspect,pack(BASE+[(name,data)]),'campaign')
        for sig in [b'GDPC',b'RIFF',b'PK\x03\x04',b'GST2',b'OggS',b'\x89PNG']:
            self.assertRaises(ValueError,inspect,pack([('project.binary',sig)]+BASE[1:]),'campaign')
    @patch('verify.audit',inspect)
    def test_external(self):
        with tempfile.TemporaryDirectory() as tmp:
            d=Path(tmp)
            (d/'index.pck').write_bytes(pack())
            for ext in ['wasm','js','html']:(d/('index.'+ext)).write_bytes(b'test')
            approved=listfiles(d)
            verify_bundle(d,'campaign',approved)
            (d/'index.js').write_bytes(b'changed')
            self.assertRaises(ValueError,verify_bundle,d,'campaign',approved)
            (d/'extra.png').write_bytes(b'x')
            self.assertRaises(ValueError,verify_bundle,d,'campaign',listfiles(d))
            (d/'link').symlink_to('index.js')
            self.assertRaises(ValueError,verify_bundle,d,'campaign',approved)
    @patch('verify.audit',inspect)
    def test_zip(self):
        with tempfile.TemporaryDirectory() as tmp:
            d=Path(tmp)
            for extra in ['', 'other.zip','../wrong.txt','GAME.EXE','remap.import']:
                with zipfile.ZipFile(d/'delivery.zip','w') as z:
                    z.writestr('game.exe',b'test')
                    z.writestr('game.pck',pack())
                    if extra:z.writestr(extra,b'x')
                if extra:self.assertRaises(ValueError,verify_bundle,d,'campaign',listfiles(d))
                else:verify_bundle(d,'campaign',listfiles(d))
    def test_stage(self):
        import os
        src=Path(os.environ.get('PINNED_SOURCE','input'))
        if not src.is_dir():self.skipTest('provide PINNED_SOURCE')
        with tempfile.TemporaryDirectory() as tmp:
            from stage import HERE,sha
            d=Path(tmp);source=d/'source'
            for n,digest in json.loads((HERE/'approved-inputs.json').read_text()).items():
                p=source/n;p.parent.mkdir(parents=True,exist_ok=True)
                assert sha((src/n).read_bytes())==digest
                shutil.copyfile(src/n,p)
            for n in ['.godot/imported/a.ctex','Ford.png','override.cfg','film.pzpack','alias.remap']:
                p=source/'godot'/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(b'sentinel')
            root=stage(source,d/'campaign')
            self.assertFalse(any(p.read_bytes()==b'sentinel' for p in root.rglob('*') if p.is_file()))
            self.assertFalse((root/'dev').exists() or (root/'tests').exists())
            self.assertRaises(ValueError,stage,source,d/'campaign')
            p=source/'godot/project.godot';p.write_bytes(b'drift')
            self.assertRaises(ValueError,stage,source,d/'modified')
            p.unlink();p.symlink_to((src/'godot/project.godot').resolve())
            self.assertRaises(ValueError,stage,source,d/'symlink')
if __name__=='__main__':unittest.main(verbosity=2)
