"""Local private candidate over accepted 0a329828; exact input and replacement pins."""
import sys,os,zipfile,json,csv,io
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='43475597a5f4ab6560f9d9d4aee6b6f67780c1bd'
profiles={'Campaign':'93d6603c579a4726ef3862814b6ac174aa053cdb8c37ac2008d39c0b2345d3bf','Centre':'3aab9aa386c5e4206a543bd1c1638a6fa8b60f713daefd229c1e46305b83316d'}
VOICE='065986cc6527792d360dc1b79d909a9680bfd9c6233b744c40738d97062b8106'
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,voice,stream):
    exe,raw=load(base/('Avereth-'+p+'-GS02-GS04-43475597.zip'),profiles[p])
    e=read_pack(raw)
    require(e['private/revision.txt']==parent.encode(),'parent')
    root=stage(HERE.parents[1],out/p,p.lower())
    for k in ['scripts/'+n+'.gd' for n in ['camp','camp_expedition','character_sheet','sheet_view','activity_menu','dialogue/approved_voice','dialogue/legacy_view','oak_stream_view','bedroll','trade_screen','ford/deck']]:
        e.pop(k+'.remap',None);e.pop(k+'c',None)
        e[k]=(root/k).read_bytes()
    data=voice.read_bytes()
    require(sha(data)==VOICE,'approved package')
    maps={}
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        rows=list(csv.DictReader(io.StringIO(z.read('QD-Pickups-Manifest.csv').decode('utf-8-sig'))))
        require(len(rows)==4 and set(z.namelist())=={'QD-Pickups-Manifest.csv'}|{r['File'] for r in rows},'membership')
        for r in rows:
            clip=z.read(r['File'])
            digest=sha(clip)
            require(digest==r['SHA256'],r['File'])
            e['private/voice/'+digest+'.bin']=clip
            maps[r['Proposed cue']]=digest
        require(set(maps)=={'QD_departure_01','QD_departure_02','QD_departure_03','QD_assisted_blanket'},'mapping')
    e['private/voice/pickups.json']=json.dumps(maps,sort_keys=True).encode()
    require(sha(e['private/dialogue/mg01.bin'])=='8bc3c6ae1c04946fdbfe5614a61bdb30ac099e1d40f369afad358a168a43fd4e','hearth')
    plate=stream.read_bytes()
    require(sha(plate)=='fa1f43b8622dfe5f564e95775b4524364f0fb1f3dd160dcfd0e9226a15ce1e47','stream')
    e['private/dialogue/stream.bin']=plate
    e['private/revision.txt']=rev.encode()
    data=repack(raw,e)
    (out/(p+'.pck')).write_bytes(data)
    (out/(p+'.json')).write_text(json.dumps({k:sha(v) for k,v in e.items()},indent=2,sort_keys=True))
    name='Avereth-'+p
    path=out/(name+'-UIReconcile-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]: z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(p,rev,len(e),sha(data),sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[4]),Path(sys.argv[5]))
