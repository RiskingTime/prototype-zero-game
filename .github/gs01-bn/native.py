"""Single-candidate Windows verification on a standard ephemeral runner."""
import hashlib, io, json, os, platform, shutil, subprocess, sys, tarfile, zipfile
from pathlib import Path

REV = '55e4b3006d3f031ff469c7467e4a60ae2ce7b3c7'
TREE = 'f929b85bf976422aa8c0c139b8693154815f8349'
ENGINE = '4.7.2.stable.official.ed1daf0bf'
ROOT = Path(os.environ['RUNNER_TEMP'])/'centreb'
REPO = Path(os.environ['GITHUB_WORKSPACE'])
OPS = Path(__file__).resolve().parent

def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)

def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def git(*args):
    return subprocess.check_output(['git','-c','core.autocrlf=false',*args],cwd=REPO)

def download(name, expected):
    dest = ROOT/name
    url = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/'+name
    subprocess.run(['curl.exe','-fsSL','--retry','3','-o',str(dest),url],check=True)
    require(digest(dest)==expected, 'Unexpected official file '+name)
    return dest

def run(exe, *args, cwd=ROOT, timeout=360):
    print('Running',Path(exe).name,*map(str,args),flush=True)
    return subprocess.run([str(exe),*map(str,args)],cwd=cwd,timeout=timeout,check=True)

def source():
    require(git('rev-parse',REV+'^{tree}').decode().strip()==TREE,'Revision drift')
    print('Game revision',REV,'tree',TREE)
    dest = ROOT/'source'
    tools = 'tools/art_isolation'
    pins = json.loads(git('show',REV+':'+tools+'/approved-inputs.json'))
    paths = list(pins)+[tools]
    # Read LF blobs directly from the approved commit, never import the checkout.
    blob = git('archive','--format=tar',REV,'--',*paths)
    with tarfile.open(fileobj=io.BytesIO(blob)) as archive:
        archive.extractall(dest,filter='data')
    for name,h in pins.items():
        require(digest(dest/name)==h,name)
    return dest

def engine():
    editor=download('Godot_v4.7.2-stable_win64.exe.zip','731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953')
    directory=ROOT/'bin'
    directory.mkdir()
    with zipfile.ZipFile(editor) as z:
        for name in z.namelist():
            if name.endswith('.exe'):
                (directory/Path(name).name).write_bytes(z.read(name))
    editor=directory/'Godot_v4.7.2-stable_win64.exe'
    shutil.copyfile(editor,directory/'godot.exe')
    os.environ['PATH']=str(directory)+os.pathsep+os.environ['PATH']
    console=directory/'Godot_v4.7.2-stable_win64_console.exe'
    version=subprocess.check_output([str(console if console.exists() else editor),'--version'],cwd=ROOT).decode(errors='replace').strip()
    require(ENGINE in version,'Engine version '+version)
    print(ENGINE)
    template=download('Godot_v4.7.2-stable_export_templates.tpz','f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011')
    templates=Path(os.environ['APPDATA'])/'Godot/export_templates/4.7.2.stable'
    templates.mkdir(parents=True)
    with zipfile.ZipFile(template) as z:
        for name in ['windows_release_x86_64.exe','windows_debug_x86_64.exe','version.txt']:
            (templates/name).write_bytes(z.read('templates/'+name))
    return editor

def main():
    require(platform.system()=='Windows' and sys.version_info>=(3,12),'Windows and Python 3.12 required')
    print('Native system',platform.platform(),platform.machine())
    ROOT.mkdir()
    os.chdir(ROOT)
    src=source()
    tools=src/'tools/art_isolation'
    sys.path.insert(0,str(tools))
    from windows_candidate import TEMPLATE
    from verify import verify_bundle
    EXE = 'PrototypeZero-Playtest-Centre.exe'
    PCK = 'PrototypeZero-Playtest-Centre.pck'
    from verify import audit
    from stage import listfiles
    editor=engine()
    project=ROOT/'centre'
    # stage.py runs Git with a minimal environment. Preserve the pinned LF bytes
    # in that exact environment, on this disposable hosted worker only.
    require(os.environ.get("RUNNER_ENVIRONMENT")=="github-hosted","Hosted runner required")
    minimal={"PATH":os.environ["PATH"],"GIT_CEILING_DIRECTORIES":str(ROOT)}
    def setting():
        return subprocess.run(['git','config','--get','core.autocrlf'],env=minimal,capture_output=True,text=True).stdout.strip()
    run("git","config","--global","core.autocrlf","false")
    if setting().lower() in ("true","yes","1"):
        run("git","config","--system","core.autocrlf","false")
    print("Git apply core.autocrlf",setting())
    require(git('rev-parse',REV+'^').decode().strip()=='f8e7a245ca5571f0953393a09c238866c4b695ef','Missing Stage B')
    os.environ['GITHUB_SHA']=REV
    for profile,tests in [('campaign',['scr01_test','skip_test']),('centre',['centre_test','centre_story'])]:
        project=ROOT/('neutral-'+profile)
        run(sys.executable,tools/'prepare.py',src,project,'--profile',profile)
        win=ROOT/(profile+'-windows')
        win.mkdir()
        run(editor,'--headless','--path',project/'godot','--export-release','Windows Desktop',win/EXE)
        require(digest(win/EXE)==TEMPLATE and set(listfiles(win))=={EXE,PCK},'unexpected Windows files')
        members=audit((win/PCK).read_bytes(),profile)
        print('Neutral',profile,'pack',len(members))
        logs=Path(os.environ['APPDATA'])/('PrototypeZero-Isolated-'+profile)/'logs'
        run(win/EXE,'--headless','--quit-after','100',cwd=win,timeout=90)
        first=(logs/'godot.log').read_text(errors='replace')
        require(ENGINE in first and 'ERROR:' not in first,'startup')
        print('Native neutral launch OK',profile)
        for test in tests:
            log=ROOT/(test+'.log')
            route=tools/(test+'.gd')
            try:
                run(editor,'--headless','--log-file',log.as_posix(),'--main-pack',(win/PCK).as_posix(),
                    '--script',route.as_posix(),cwd=ROOT,timeout=320)
            finally:
                if log.exists():print(log.read_text(errors='replace')[-600:])
            result=log.read_text(errors='replace')
            require('PASSED' in result and 'ERROR:' not in result and 'FAIL' not in result,test)
    print('NATIVE NEUTRAL FALLBACK PASSED. PRIVATE MEDIA NOT PRESENT.')

if __name__=='__main__':
    main()
