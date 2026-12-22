"""Build approved QD voices over the exact accepted GS05 private packages."""
import sys,os,zipfile,json,csv,io
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='044b3a05d229ba77ae069ffc2fdbc0ec1ccaf85c'
profiles={'Campaign':'cf339d70526bce7df9e96dc18e491aa4d4bbabff7c58e8346bdf34b2b124f41a','Centre':'54a2a6668313ffd050112b4bf019a82d2199c0914baaab03608c291520f3d838'}
VOICE='d2c8ae9c1924330a39ae4ef873a260cfad0ff4dff1aef548faa54fa0f7a7f447'
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,voice):
    exe,raw=load(base/('Avereth-'+p+'-GS05-044b3a05.zip'),profiles[p])
    e=read_pack(raw)
    require(e['private/revision.txt']==parent.encode(),'parent')
    root=stage(HERE.parents[1],out/p,p.lower())
    for k in ['scripts/dialogue/approved_voice.gd','scripts/camp_expedition.gd','scripts/oak_stream_view.gd']:
        e.pop(k+'.remap',None);e.pop(k+'c',None)
        e[k]=(root/k).read_bytes()
    data=voice.read_bytes()
    require(sha(data)==VOICE,'approved package')
    maps={}
    counts={}
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        require(len(z.namelist())==43 and len(set(z.namelist()))==43,'archive membership')
        rows=list(csv.DictReader(io.StringIO(z.read('Selections.csv').decode('utf-8-sig'))))
        for r in rows:
            q,c=r['Quest'],r['Cue']
            table={'C':'oak_camp' if q=='Oak' else 'bridge_preview','S':'oak_stream','F':'ford_return'}[c[0]]
            require(q in ['Oak','Bridge'] and r['Decision']=='Approved','permission')
            authored=json.loads(e['data/'+table+'.json'])[c]
            require(authored['speaker']==r['Speaker'] and authored['text']==r['Subtitle'],r['Key'])
            path=r['Godot path']
            expected=json.loads(e['data/camp_voices.json'])[q.lower()+'.'+c] if c[0]=='C' else authored['voice']
            require(path==expected and path.startswith('res://voice/pz/') and path not in maps,path)
            clip=z.read(path.removeprefix('res://'))
            digest=sha(clip)
            require(digest==r['Ogg SHA256'] and clip.startswith(b'OggS'),r['Key'])
            e['private/voice/'+digest+'.bin']=clip
            maps[path]=digest
            counts[table]=counts.get(table,0)+1
        require(len(maps)==42 and counts=={'oak_camp':13,'oak_stream':12,'ford_return':9,'bridge_preview':8},counts)
        require(set(z.namelist())=={'Selections.csv'}|{k.removeprefix('res://') for k in maps},'membership')
    e['private/voice/questing_day.json']=json.dumps(maps,sort_keys=True).encode()
    e['private/revision.txt']=rev.encode()
    data=repack(raw,e)
    (out/(p+'.pck')).write_bytes(data)
    (out/(p+'.json')).write_text(json.dumps({k:sha(v) for k,v in e.items()},indent=2,sort_keys=True))
    print(p,rev,len(e),sha(data),flush=True)
    name='Avereth-'+p
    path=out/(name+'-QDVoice-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]:
            z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(path.name,sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[4]))
