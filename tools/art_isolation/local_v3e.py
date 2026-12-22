"""Private local iteration. Only approved bytes from the exact BN3 pair and two isolated plates."""
import os,json,sys,zipfile,struct
from pathlib import Path
from renewal import read_pack,repack,load,sha,require,HERE,stage,EXE
BASE="b37a14b3b883eeeea103920a9b67536cb2739dde"
ZIPS={"Campaign":"a59d2fcfac955665bde0dd8b6fd7f023defad3d77844e7194ea999c7e8ec04e4","Centre":"da7a83588620e2646bf3f4abab194815c8e3293f3441971ce9f1c3a34c9715dd"}
PLATES={"private/opening/gate.bin":("3.png","8ca549e71f21311ca2f1e1d3db76672a4afec588dfbd8306949dc8d5af6d02bc"),
"private/creator/forest.bin":("1.png","9626a67f7685690ffc025c2e14feb97cd38fe840d53d9e728f770e88bcb8d37c")}
def build(profile,baseline,assets,out,zip_output):
    name="Avereth-"+profile
    exe,raw=load(baseline/(name+"-BN3-b37a14b.zip"),ZIPS[profile])
    e=read_pack(raw)
    require(e['private/revision.txt']==BASE.encode(),"wrong parent")
    before={k:sha(v) for k,v in e.items()}
    for k,(f,h) in PLATES.items():
        b=(assets/f).read_bytes()
        require(sha(b)==h and struct.unpack(">II",b[16:24])==(1280,800),"unapproved "+f)
        e[k]=b
    revision=sha(BASE.encode()+(HERE/'staged.json').read_bytes()+Path(__file__).read_bytes())[:40]
    os.environ['PZ_REVISION']=revision
    root=stage(HERE.parents[1],out/profile,profile.lower())
    e["private/revision.txt"]=revision.encode()
    for n in ['opening_screen','character_creation','ornate']:
        f='scripts/'+n+'.gd'
        if f+'.remap' in e:
            require((f+'c').encode() in e.pop(f+'.remap'),'remap')
            del e[f+'c']
        e[f]=(root/f).read_bytes()
    inv={k:sha(v) for k,v in e.items()}
    delta={k for k in set(inv)|set(before) if inv.get(k)!=before.get(k)}
    require(delta==set(PLATES)|{'scripts/ornate.gd.remap','scripts/ornate.gdc','scripts/ornate.gd','scripts/character_creation.gd','scripts/opening_screen.gd','private/revision.txt'},'unexpected changes')
    pck=repack(raw,e)
    (out/(profile+'.pck')).write_bytes(pck)
    (out/(profile+'.json')).write_text(json.dumps(inv,sort_keys=True,indent=2))
    (out/'revision').write_text(revision)
    print(profile,revision,len(inv),sha(pck),flush=True)
    if not zip_output:return
    bundle=out/(name+'-V3E-'+revision[:8]+'.zip')
    with zipfile.ZipFile(bundle,'x') as z:
        for k,v in [('.exe',exe),('.pck',pck)]:
            z.writestr(zipfile.ZipInfo(name+k),v,compress_type=zipfile.ZIP_DEFLATED,compresslevel=1)
    with zipfile.ZipFile(bundle) as z:
        require(z.namelist()==[name+'.exe',name+'.pck'] and sha(z.read(name+'.exe'))==EXE,'members')
        packed=z.read(name+'.pck')
        require(packed==pck and read_pack(packed)==e,'contents')
    print(bundle.name,sha(bundle.read_bytes()),EXE,flush=True)
if __name__=='__main__':
    build(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]),Path(sys.argv[4]),'--zip' in sys.argv)
