"""Build only from verified 07f9700a packages and isolated local source."""
import sys,os,zipfile,json
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='07f9700af1392e7e60c5bc8fec40837daaf41efe'
profiles={'Campaign':'ff88cd7ddaed77668918c58fdd3974b2d8cdc3ccf5af5985969cbcb01e70ec66','Centre':'a13229cc8afc553955c05a37b9fafd4710ab7adad94d1a6124fdb1240ddcefc4'}
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,package):
    exe,raw=load(base/('Avereth-'+p+'-GS03-07f9700a.zip'),profiles[p])
    e=read_pack(raw)
    require(e['private/revision.txt']==parent.encode(),'parent')
    root=stage(HERE.parents[1],out/p,p.lower())
    for f in ['activity_menu','character_creation','cinematic','dialogue/dialogue','ford/presentation/ford_view','oak_stream_view']:
        k='scripts/'+f+'.gd'
        require(e[k]==(root/k).read_bytes(),k)
    for k in ['scripts/camp.gd','scripts/forest.gd']:
        e[k]=(root/k).read_bytes()
    e['private/revision.txt']=rev.encode()
    data=repack(raw,e)
    (out/(p+'.pck')).write_bytes(data)
    (out/(p+'.json')).write_text(json.dumps({k:sha(v) for k,v in e.items()},indent=2,sort_keys=True))
    print(p,rev,len(e),sha(data),flush=True)
    if not package:return
    name='Avereth-'+p
    path=out/(name+'-GS03-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]:
            z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(path.name,sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),'--zip' in sys.argv)
