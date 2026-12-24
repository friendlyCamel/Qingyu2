"""Create a fresh x64 Windows installation tree from pinned inputs."""
import hashlib,json,os,shutil,subprocess,sys,zipfile
from pathlib import Path
def run(*args,**kw):
    subprocess.run(args,check=True,**kw)
def sha(path):
    with path.open("rb") as file:return hashlib.file_digest(file,"sha256").hexdigest()
os.chdir(Path(__file__).resolve().parent)
cache=Path(os.environ.get("QINGYU_CACHE","downloads")).absolute()
cache.mkdir(exist_ok=True)
archives=[]
for item in json.loads(Path("downloads.lock.json").read_text()):
    file=cache/item['file']
    if not file.exists():
        part=file.with_suffix(".part")
        run("curl","-fLsS","--retry","3","-o",part,item["url"])
        if sha(part)!=item["sha256"]:raise ValueError(file.name)
        part.rename(file)
    if sha(file)!=item["sha256"]:raise ValueError(file.name)
    archives.append(file)
p=Path("payload")
if p.exists():raise SystemExit("Use a fresh build directory without a payload folder.")
p.mkdir()
for f in archives:
 if f.name=="translate.zip":
    with zipfile.ZipFile(f) as z:
        for n in z.namelist():
            relative=Path(n).relative_to("translate-zh_en-1_9")
            if not n.endswith('/') and 'stanza' not in relative.parts:
                target=p/'assets/en'/relative
                target.parent.mkdir(parents=True,exist_ok=True)
                target.write_bytes(z.read(n))
    continue
 with zipfile.ZipFile(f) as z:
  for n in z.namelist():
   if n.endswith(('/', '.pyc')) or '__pycache__' in n:continue
   if n.startswith("PySide6/"):
    if not (n.startswith(("PySide6/support/","PySide6/plugins/styles/")) or n in ['PySide6/'+b for b in ('__init__.py _config.py _git_pyside_version.py QtCore.pyd QtNetwork.pyd Qt6Network.dll QtGui.pyd QtWidgets.pyd Qt6Core.dll Qt6Gui.dll Qt6Widgets.dll pyside6.abi3.dll plugins/platforms/qwindows.dll plugins/platforms/qoffscreen.dll plugins/imageformats/qico.dll plugins/imageformats/qjpeg.dll plugins/imageformats/qgif.dll plugins/imageformats/qwebp.dll translations/qtbase_zh_CN.qm').split()]):continue
   if n.startswith('msvc_runtime') and '.dist-info' not in n:
    if '/Scripts/' in n and n.endswith('.dll'):(p/Path(n).name).write_bytes(z.read(n))
    continue
   if n.endswith(('.pyi','.cat','.lib','.h','.hpp','.pxd')) or '/tests/' in n or n.startswith(('numpy/doc/','numpy/f2py/tests/','numpy/core/include/')):continue
   z.extract(n,p)
(p/'python311._pth').write_text("python311.zip\n.\napp\nimport site\n")

for name in ["NOTICE.txt","guide.txt","../LICENSE"]:shutil.copy(name,p)
shutil.copytree("licenses",p/"licenses")
shutil.copy("../mcp/tools.json",p)
for file in ["main.py","controls.py","window.py","core.py","collaboration.py","mcp_bridge.py","agent_check.py"]:
    (p/"app").mkdir(exist_ok=True)
    shutil.copy(Path("app")/file,p/"app")
tl=Path(subprocess.check_output(["kpsewhich","-var-value=TEXMFROOT"],text=True).strip())
for n in ("LICENSE.TL","LICENSE.CTAN","texmf-dist/doc/fonts/fandol/COPYING","texmf-dist/doc/fonts/fandol/README","texmf-dist/doc/latex/base/lppl.txt"):
    shutil.copy(tl/n,p/"licenses"/("Fandol-"+Path(n).name if "fandol" in n else Path(n).name))
Path("assets").mkdir(exist_ok=True)
run(sys.executable,"-B","bundle.py")
for file in ["tex.zip","TeX-packages.txt"]:shutil.copy(Path("assets")/file,p/"assets")
shutil.copy("../macos/src/blank.tex",p/"assets")
sample=p/"assets/sample"
(sample/"figures").mkdir(parents=True)
shutil.copy("samples/main.tex",sample)
shutil.copy("../macos/src/wave.tex","assets")
def latex(folder,file):
    run("xelatex","-no-shell-escape","-halt-on-error","-interaction=batchmode",file,cwd=folder)
latex("assets","wave.tex")
shutil.copy("assets/wave.pdf",sample/"figures")
for _ in range(2):latex(sample,"main.tex")
for ext in ("log","aux"):(sample/("main."+ext)).unlink(missing_ok=True)
run(sys.executable,"-B","icon.py")
shutil.copy("qingyu.ico",p)
rc="app.rc"
if os.getenv("QINGYU_RC"):
    run(os.environ['QINGYU_RC'],os.environ['QINGYU_ZIG_LIB'],'/fo','app.res','app.rc')
    rc='app.res'
run("zig","cc","-target","x86_64-windows-gnu","-municode","-Wl,--subsystem,windows","-Os","-s","-o",p/"晴雨二号.exe","launcher.c",rc,"-lshell32","-luser32")
def entry(q):
    return ('RMDir' if q.is_dir() else 'Delete')+' "$INSTDIR\\'+str(q.relative_to(p)).replace('/','\\').replace('$','$$')+'"\n'
paths=sorted(p.rglob('*'),key=lambda v:len(v.parts),reverse=True)
Path('files.nsh').write_text(''.join(map(entry,paths)),encoding='utf-8')
run('makensis','-INPUTCHARSET','UTF8','-V3','installer.nsi')
print(sha(Path("Qingyu2-Windows-x64-Setup.exe")))
