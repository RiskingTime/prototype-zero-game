"""Build only from verified 1db12c82 packages and isolated local source."""
import sys,os,zipfile,json
from pathlib import Path
from renewal import load,read_pack,repack,sha,stage,require,HERE,EXE
parent='1db12c82d0a09e6997c7adbfdf9a9d15d632ae9b'
profiles={'Campaign': '03728cfb6474d991a768f701fbd5dceaf61f7fed2dad0ca372079ab1c3c7dee3', 'Centre': '8c805a5eb6014d109c001e48e7e5afd3b99f225c76b4e28ee5beb9bb83b763db'}
rev=sha(parent.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
os.environ['PZ_REVISION']=rev
def build(p,base,out,package):
    exe,raw=load(base/('Avereth-'+p+'-GS04-1db12c82.zip'),profiles[p])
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
    path=out/(name+'-GS04-'+rev[:8]+'.zip')
    with zipfile.ZipFile(path,'x') as z:
        for ext,b in [('.exe',exe),('.pck',data)]:
            z.writestr(zipfile.ZipInfo(name+ext),b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(path) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'membership')
        require(read_pack(z.read(name+'.pck'))==e,'inventory')
    print(path.name,sha(path.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),'--zip' in sys.argv)
