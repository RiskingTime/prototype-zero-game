"""Single-candidate Windows verification on a standard ephemeral runner."""
import hashlib, io, json, os, platform, shutil, subprocess, sys, tarfile, zipfile
from pathlib import Path

REV = '9dbd6a48e633f11f58c288ae6372fcf99df61b9e'
TREE = '5decb8cf0be4c7e8f8347bf4dd36d60e4690a364'
ENGINE = '4.7.2.stable.official.ed1daf0bf'
ROOT = Path(os.environ['RUNNER_TEMP'])/'ford36d'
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
    from windows_candidate import assemble, EXE, PCK, TEMPLATE
    from verify import audit
    from stage import listfiles
    editor=engine()
    project=ROOT/'campaign'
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
    run(sys.executable,tools/'prepare.py',src,project,'--profile','campaign')
    data=(project/'godot/project.godot').read_text()
    for field in ['config/use_custom_user_dir=true','config/custom_user_dir_name="PrototypeZero-Isolated-campaign"','config/ford_presentation="grid"','run/main_scene="res://scenes/opening_screen.tscn"']:
        require(field in data,field)
    win=ROOT/'export'
    win.mkdir()
    run(editor,'--headless','--path',project/'godot','--export-release','Windows Desktop',win/EXE)
    require(digest(win/EXE)==TEMPLATE,'Windows template changed')
    held=ROOT/'held'
    assemble(win,held)
    package=held/'PrototypeZero-Questing-Day.zip'
    original=digest(package)
    check=ROOT/'extracted'
    with zipfile.ZipFile(package) as z:
        require(z.namelist()==[EXE,PCK] and z.testzip() is None,'ZIP contents')
        z.extractall(check)
    files=listfiles(win)
    require(listfiles(check)==files,'Extracted files differ')
    members=audit((check/PCK).read_bytes(),'campaign')
    print('Verified campaign PCK entries',len(members),'fonts',sum(k.endswith('.fontdata') for k in members))
    # Launch the actual unmodified executable first, with automatic sibling PCK discovery.
    game=check/EXE
    logs=Path(os.environ['APPDATA'])/'PrototypeZero-Isolated-campaign/logs'
    require(not logs.exists(),'Existing game profile')
    run(game,'--headless','--quit-after','100',cwd=check,timeout=90)
    first=(logs/'godot.log').read_text(errors='replace')
    require(ENGINE in first and 'SCRIPT ERROR' not in first and 'ERROR:' not in first,'Startup log '+first[-1200:])
    print('Native startup verified. Isolated user directory',logs.name,logs.parent.name)
    # External reviewed test, excluded from package. Real scenes, buttons, combat and travel.
    route=ROOT/'day.gd'
    shutil.copyfile(src/'godot/tests/ford_day_writer_test.gd',route)
    log=ROOT/'route.log'
    # Release templates may ignore an external --script. Use the native Windows
    # editor binary as a test host with the actual extracted PCK as the main pack.
    try:
        run(editor,'--headless','--log-file',log.as_posix(),'--main-pack',(check/PCK).as_posix(),
            '--script',route.as_posix(),cwd=ROOT,timeout=210)
    finally:
        if log.exists():
            print(log.read_text(errors='replace')[-850:])

    result=log.read_text(errors='replace')
    markers=['Ford seed 0 reached Day 2 via F11','Ford seed 4 reached Day 2 via ASSIST','Ford seed 5 escort_review to Title','Ford seed 6 escort_review to Title','FORD DAY WRITER PASSED: 289 checks']
    print('\n'.join(line for line in result.splitlines() if line.startswith(('Ford seed','FORD DAY','FAIL','ERROR:','SCRIPT ERROR'))))
    require(all(m in result for m in markers) and 'SCRIPT ERROR' not in result and 'ERROR:' not in result and 'FAIL' not in result,'Route failed: '+result[-950:])
    require({p.name for p in check.iterdir()}=={EXE,PCK} and listfiles(check)==files and digest(package)==original,'Post-run drift')
    print('NATIVE WINDOWS HEADLESS CAMPAIGN PASSED',original,flush=True)

if __name__=='__main__':
    main()
