"""Build only from verified 44674c4c packages and isolated local source."""
import sys,os,zipfile,json
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='44674c4c97cd7679ad28373530e4eff0f7094fe5'
profiles={'Campaign': '7ac4bd1c6c6e0ca83429cee9e2713a6492eff1faad9ff0a66204f6b15ac2c3e0', 'Centre': 'a0786ed6ccf055c12e970241abc549bdc6784e64b397ff424ca944b00c09982d'}
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,package):
    exe,raw=load(base/('Avereth-'+p+'-GS04-44674c4c.zip'),profiles[p])
    e=read_pack(raw)
    require(e['private/revision.txt']==parent.encode(),'parent')
    root=stage(HERE.parents[1],out/p,p.lower())
    for f in ['activity_menu','character_creation','cinematic','oak_stream_view']:
        k='scripts/'+f+'.gd'
        require(e[k]==(root/k).read_bytes(),k)
    for k in ['scripts/camp.gd','scripts/forest.gd']:
        e[k]=(root/k).read_bytes()
    paths=['scripts/ford/'+x+'.gd' for x in ['ford_board','presentation/ford_projection','presentation/ford_view','deck']]
    if p=='Centre': paths+=['dev/actor_inspector.gd','dev/ford_direct_overlay.gd']
    for k in paths:
        e.pop(k+'.remap',None)
        e.pop(k+'c',None)
        e[k]=(root/k).read_bytes()
    import csv,io
    e["scripts/dialogue/dialogue.gd"]=(root/"scripts/dialogue/dialogue.gd").read_bytes()
    voice=Path(sys.argv[5]).read_bytes()
    require(sha(voice)=="95df8680151394fc08747d2bcdd9141e03fd3fff54d3f26204623cf6b45f6d9d","voice ZIP")
    cues={}
    lines=json.loads(e["data/dialogue/MG01.json"])["lines"]
    with zipfile.ZipFile(io.BytesIO(voice)) as z:
        manifest=z.read("MG01-Manifest.csv")
        require(sha(manifest)=="53d2fe4302ee9617614490fc0bbec60464eb3e721f584fc1eb88ff41fbcdbabb","manifest")
        for row in csv.DictReader(io.StringIO(manifest.decode("utf-8-sig"))):
            k=row["Cue"]
            clip=z.read(row["File"])
            require(k not in cues and row["Owner status"]=="Approved" and sha(clip)==row["SHA256"],k)
            require(lines[k]["speaker"]==row["Speaker"] and lines[k]["text"]==row["Script"],k)
            cues[k]=dict(speaker=row["Speaker"],text=row["Script"],sha=sha(clip))
            e["private/voice/"+sha(clip)+".bin"]=clip
    require(len(cues)==24 and len(lines)==31 and set(cues)=={k for k,v in lines.items() if v["speaker"]!="You"},"coverage")
    e["private/voice/MG01.json"]=json.dumps(cues,sort_keys=True).encode()
    plate=Path(sys.argv[4]).read_bytes()
    require(sha(plate)=='a6ba65f239c725168e4813092470dda87b48955ee31f16f88dbe4d64d33091a5','plate')
    e['private/ford/v3.bin']=plate
    e['private/revision.txt']=rev.encode()
    data=repack(raw,e)
    (out/(p+'.pck')).write_bytes(data)
    (out/(p+'.json')).write_text(json.dumps({k:sha(v) for k,v in e.items()},indent=2,sort_keys=True))
    print(p,rev,len(e),sha(data),flush=True)
    if not package:return
    name='Avereth-'+p
    path=out/(name+'-GS05-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]:
            z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(path.name,sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),'--zip' in sys.argv)
