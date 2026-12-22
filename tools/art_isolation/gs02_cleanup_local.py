"""Local private candidate over accepted 0a329828; exact input and replacement pins."""
import sys,os,zipfile,json,csv,io
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='0a3298281c005e46c6c1bf9e6a26e73b559af513'
profiles={'Campaign':'bfad4aa91583a700535619314a25ad33586ca822a53b594630a7e0104a0b2a46','Centre':'a3a449f1877e099e2c83faed43a1017c8e41b76f383eb48f6c2b705b5a86ff61'}
VOICE='065986cc6527792d360dc1b79d909a9680bfd9c6233b744c40738d97062b8106'
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,voice):
    exe,raw=load(base/('Avereth-'+p+'-QDVoice-0a329828.zip'),profiles[p])
    e=read_pack(raw)
    require(e['private/revision.txt']==parent.encode(),'parent')
    root=stage(HERE.parents[1],out/p,p.lower())
    for k in ['scripts/'+n+'.gd' for n in ['camp','camp_expedition','character_sheet','sheet_view','activity_menu','dialogue/approved_voice','dialogue/legacy_view','oak_stream_view']]:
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
    e['private/revision.txt']=rev.encode()
    data=repack(raw,e)
    (out/(p+'.pck')).write_bytes(data)
    (out/(p+'.json')).write_text(json.dumps({k:sha(v) for k,v in e.items()},indent=2,sort_keys=True))
    name='Avereth-'+p
    path=out/(name+'-GS02-GS04-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]: z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(p,rev,len(e),sha(data),sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[4]))
