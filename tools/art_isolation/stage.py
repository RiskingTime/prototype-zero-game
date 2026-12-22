"""Materialize only pinned source, in a fresh directory, before the first Godot process."""
import argparse,hashlib,json,os,subprocess
from pathlib import Path
HERE=Path(__file__).resolve().parent
def require(ok,msg):
    if not ok: raise ValueError(str(msg))
def sha(data):return hashlib.sha256(data).hexdigest()
def listfiles(root):
    result={}
    for p in root.rglob('*'):
        require(not p.is_symlink(),p)
        if not p.is_dir():
            require(p.is_file(),p)
            result[p.relative_to(root).as_posix()]=sha(p.read_bytes())
    return result
def stage(source,out,profile='campaign',tests=False):
    source=Path(source).resolve(strict=True)
    out=Path(out).absolute()
    require(not out.exists() and not out.is_symlink() and not out.resolve().is_relative_to(source/'godot'),'stage requires new directory outside source project')
    pins=json.loads((HERE/'approved-inputs.json').read_text())
    out.mkdir(parents=True)
    for name,digest in pins.items():
        p=source/name
        require(name.startswith('godot/') and '..' not in p.parts and p.resolve()==p and p.is_file(),name)
        data=p.read_bytes()
        require(sha(data)==digest,'source changed: '+name)
        q=out/name
        q.parent.mkdir(parents=True,exist_ok=True)
        q.write_bytes(data)
    patch=(HERE/'placeholder.patch').read_bytes()
    require(sha(patch)==(HERE/'patch.sha256').read_text().strip(),'patch drift')
    subprocess.run(['git','apply','--whitespace=error','-'],cwd=out,input=patch,check=True,
                   env={'PATH':os.environ['PATH'],'GIT_CEILING_DIRECTORIES':str(out.parent)})
    require(listfiles(out)==json.loads((HERE/'staged.json').read_text()),'unexpected staging output')
    root=out/'godot'
    import shutil
    if not tests:shutil.rmtree(root/'tests')
    if not tests and profile=='campaign':shutil.rmtree(root/'dev')
    project=root/'project.godot'
    text=project.read_text()
    main='run/main_scene="res://scenes/opening_screen.tscn"'
    require(text.count(main)==1 and 'custom_user_dir' not in text,'main or profile changed')
    if profile!='centre' and (root/'dev/centre').exists():
        shutil.rmtree(root/'dev/centre')
    if profile in ('developer','centre'):
        text=text.replace(main,'run/main_scene="res://dev/private_playtest.tscn"')
        preset=root/'export_presets.cfg'
        preset.write_text(preset.read_text().replace('dev/*,tests/*','tests/*,dev/ford_direct.gd,dev/ford_one_crossing.gd'))
        if profile=='centre':
            import re
            revision=os.environ.get('GITHUB_SHA',os.environ.get('PZ_REVISION',''))
            require(re.fullmatch('[0-9a-f]{40}',revision),'set PZ_REVISION to the source commit')
            text=text.replace('res://dev/private_playtest.tscn','res://dev/centre/menu.tscn')
            text=text.replace('[application]',f'[application]\nconfig/centre_revision="{revision}"')
    # Geometry is validated separately by the pinned scenario in prepare.py.
    presentation='projected' if profile=='developer' else 'grid'
    user='PrototypeZero-Isolated-'+profile+('-tests' if tests else '')
    project.write_text(text.replace('[application]',f'[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="{user}"\nconfig/placeholder_profile="{profile}"\nconfig/ford_presentation="{presentation}"'))
    (out/'preimport.json').write_text(json.dumps(listfiles(root),sort_keys=True))
    return root
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('source',type=Path);p.add_argument('destination',type=Path)
    p.add_argument('--profile',choices=['developer','campaign','centre'],default='campaign')
    p.add_argument('--tests',action='store_true')
    a=p.parse_args()
    print(stage(a.source,a.destination,a.profile,a.tests))
