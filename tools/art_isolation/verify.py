"""Fail closed on unexpected pack members, external files or unverified payloads."""
import hashlib,argparse,io,json,re,struct,zipfile
from pathlib import Path, PurePosixPath
from stage import HERE,require,sha,listfiles

def canonical(name):
    require(name and name.isascii() and not any(ord(c)<32 for c in name),repr(name))
    require(not any(c in name for c in ':\\') and not name.startswith('/'),name)
    require(all(x not in ('','.','..') and not x.endswith((' ','.')) for x in name.split('/')),name)
    return name.casefold()

def allowed(profile):
    names=set(['project.binary','.godot/uid_cache.bin','.godot/global_script_class_cache.cfg','.godot/extension_list.cfg'])
    for item in json.loads((HERE/'staged.json').read_text()):
        name=item.removeprefix('godot/')
        if name.startswith(('tests/','dev/')) and (profile=='campaign' or not name.startswith('dev/')):continue
        if name.startswith('dev/centre/') and profile!='centre':continue
        if name in ('project.godot','export_presets.cfg','dev/ford_direct.gd','dev/ford_one_crossing.gd'):continue
        if name.endswith(('.ttf','.woff2')):
            names.add(name+'.import')
        else:
            names.add(name)
            if name.endswith('.gd'):names.update((name+'c',name+'.remap'))
            if name.endswith(('.tscn','.tres')):names.add(name+'.remap')
    return names

def inspect(data,profile):
    reader=io.BytesIO(data)
    def read(fmt):
        n=struct.calcsize('<'+fmt)
        b=reader.read(n)
        require(len(b)==n,'truncated index')
        return struct.unpack('<'+fmt,b)
    magic,version,major,minor,patch,flags,base,offset=read('4s5I2Q')
    require(magic==b'GDPC' and version==4 and major==4 and flags==2 and 96<=base<=offset<len(data),'not a supported standalone PCK')
    require(not any(data[40:base]),'unexpected header data')
    reader.seek(offset)
    count,=read('I')
    require(0<count<10000,'invalid count')
    known=allowed(profile)
    names=set()
    entries={}
    targets=set()
    intervals=[]
    for i in range(count):
        size,=read('I')
        require(0<size<=2048,'invalid name')
        name=reader.read(size).rstrip(b'\0').decode().removeprefix('res://')
        key=canonical(name)
        require(key not in names,'duplicate '+name)
        names.add(key)
        pos,n,digest,flags=read('QQ16sI')
        pos+=base
        require(flags==0 and pos+n<=offset,'unsupported entry '+name)
        payload=data[pos:pos+n]
        require(hashlib.md5(payload,usedforsecurity=False).digest()==digest,'invalid PCK checksum '+name)
        require(not payload.startswith((b'PK\x03\x04',b'\x89PNG',b'OggS',b'RIFF',b'GDST',b'GST2',b'\xff\xd8\xff',b'GDPC')),'nested media '+name)
        require(name in known or name.startswith(('.godot/imported/','.godot/exported/')),'unlisted '+name)
        if name.endswith(('.remap','.import')):
            refs=re.findall(r'(?m)^path(?:\.\w+)?="res://([^"]+)"',payload.decode())
            require(refs,'empty remap '+name)
            for ref in refs:
                canonical(ref)
                if name.endswith('.import'):
                    require(ref.startswith('.godot/imported/'+Path(name[:-7]).name+'-') and ref.endswith('.fontdata'),ref)
                elif name.endswith('.gd.remap'):
                    require(ref==name[:-6]+'c',ref)
                else:
                    require(ref.startswith('.godot/exported/') and ref.endswith(('.scn','.res')),ref)
                targets.add(ref)
        if n:intervals.append((pos,pos+n))
        entries[name]=sha(payload)
    require(targets<=entries.keys(),'missing remap target')
    require(entries.keys()-known<=targets,'orphan imports')
    require('project.binary' in entries,'missing project settings')
    main='dev/centre/menu.tscn' if profile=='centre' else 'dev/private_playtest.tscn' if profile=='developer' else 'scenes/opening_screen.tscn'
    for item in (main,'scenes/ford_session.tscn','data/ford/enc_001.json'):
        require(item in entries or item+'.remap' in entries,'missing '+item)
    end=base
    for start,stop in sorted(intervals):
        require(start>=end and not any(data[end:start]),'overlap or unexpected gap')
        end=stop
    require(not any(data[end:offset]),'unindexed data')
    require(reader.tell()==len(data),'trailing data')
    return entries

def audit(data,profile):
    entries=inspect(data,profile)
    expected={'campaign':'9ed5999b55c29ce2a816d6f1450c6924b5029e26f85034fb030c0a2c356f2f55',
              'developer':'649e7b0892bc967b2e7eaf2ec6d98a5c05b42a9532c2712bfbed8f17d4c83ed6'}
    require(entries.get("data/ford/enc_001.json")==expected['campaign' if profile=='centre' else profile],"wrong crossing configuration")
    main=b'dev/centre/menu.tscn' if profile=='centre' else b'dev/private_playtest.tscn' if profile=='developer' else b'scenes/opening_screen.tscn'
    offset=struct.unpack_from('<Q',data,32)[0]
    settings=data[0:offset]
    require(main in settings and ('PrototypeZero-Isolated-'+profile).encode() in settings,'profile missing')
    return entries

def verify_bundle(folder,profile,approved):
    # Require a reviewed, detached set of byte digests. Never trust an in-package manifest.
    folder=Path(folder)
    require(folder.is_dir() and not folder.is_symlink(),'invalid directory')
    observed=listfiles(folder)
    require(observed==approved,'bundle differs from reviewed file inventory')
    seen=set()
    def contents(files):
        local=set()
        for name,data in files:
            key=canonical(name)
            require(key not in local and '/' not in key,'duplicate or nested name '+name)
            local.add(key)
            suffix=PurePosixPath(key).suffix
            require(suffix in {'.exe','.pck','.md','.txt','.js','.html','.wasm'},name)
            if suffix=='.pck':
                audit(data,profile)
                seen.add(name)
        require(sum(x.endswith('.pck') for x in local)==1,'expected exactly one pack')
        require(any(x.endswith('.exe') for x in local) or all('index.'+ext in local for ext in ('html','js','wasm')),'missing launcher')
    if len(observed)==1 and next(iter(observed)).lower().endswith('.zip'):
        with zipfile.ZipFile(folder/next(iter(observed))) as z:
            require(sum(x.file_size for x in z.infolist())<=1024**3,'oversized archive')
            require(all((x.external_attr>>16)&0o170000!=0o120000 and not x.flag_bits&1 for x in z.infolist()),'link or encrypted member')
            contents((x.filename,z.read(x)) for x in z.infolist())
    else:contents((n,(folder/n).read_bytes()) for n in observed)
    require(seen,'missing pack')

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('path',type=Path)
    p.add_argument('--profile',choices=['campaign','developer','centre'],required=True)
    p.add_argument('--reviewed',type=Path)
    a=p.parse_args()
    if a.reviewed:
        require(not a.reviewed.resolve().is_relative_to(a.path.resolve()),'detached manifest required')
        verify_bundle(a.path,a.profile,json.loads(a.reviewed.read_text()))
        print('Bundle matched reviewed bytes and pack policy')
    else:
        print(len(audit(a.path.read_bytes(),a.profile)),'PCK entries checked. No delivery clearance.')
