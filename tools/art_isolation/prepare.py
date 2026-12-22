"""Stage the selected profile, validate its exact delta and then import."""
import argparse,json,os,subprocess
from pathlib import Path
from stage import stage,require,listfiles
def prepare(source,dest,profile,tests):
    root=stage(source,dest,profile,tests)
    inventory=json.loads((dest/'preimport.json').read_text())
    def run(*args):
        subprocess.run(['godot','--headless','--path',str(root),*args],check=True,cwd=dest)
    require(listfiles(root)==inventory,'stage modified')
    if profile=='developer':
        sentinel=root/'.ford-staging'
        sentinel.touch(exist_ok=False)
        try:
            run('--script','res://dev/ford_one_crossing.gd')
        finally:
            sentinel.unlink()
        inventory['data/ford/enc_001.json']='649e7b0892bc967b2e7eaf2ec6d98a5c05b42a9532c2712bfbed8f17d4c83ed6'
    require(listfiles(root)==inventory,'unreviewed pre-import delta')
    (dest/'final-inputs.json').write_text(json.dumps(inventory,sort_keys=True))
    run('--editor','--import')
    after=listfiles(root)
    require(all(after.get(n)==v for n,v in inventory.items()),'source changed during import')
    for n in after.keys()-inventory.keys():
        if n.startswith('.godot/imported/'):
            require(n.endswith(('.md5','.fontdata')) and any(n.startswith('.godot/imported/'+Path(p).name+'-') for p in inventory if p.endswith(('.ttf','.woff2'))),n)
        elif not n.startswith('.godot/'):
            require((n.endswith('.uid') and n[:-4] in inventory) or (n.endswith(('.woff2.import','.ttf.import')) and n[:-7] in inventory),n)
    return root
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('source',type=Path);p.add_argument('destination',type=Path)
    p.add_argument('--profile',choices=['campaign','developer','centre'],required=True)
    p.add_argument('--tests',action='store_true')
    a=p.parse_args()
    print(prepare(a.source,a.destination.absolute(),a.profile,a.tests))
