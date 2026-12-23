from pathlib import Path
import hashlib,zipfile,subprocess,re
base=Path(subprocess.check_output(['kpsewhich','-var-value=TEXMFROOT'],text=True).strip())
lst="""latex latexconfig latex-fonts latex-bin tools graphics-cfg graphics graphics-def colorprofiles xcolor l3kernel l3backend l3packages l3experimental
amsmath amsfonts amscls babel babel-english hyphen-base hyph-utf8 hyphen-english firstaid latex-firstaid unicode-data xetex xetexconfig xetex-def tex-ini-files iftex fontspec xunicode xecjk ctex fandol zhnumber everysel everyhook atbegshi atveryend etoolbox kvoptions kvsetkeys kvdefinekeys letltxmacro pdftexcmds infwarerr intcalc bigintcalc bitset ltxcmds stringenc gettitlestring refcount rerunfilecheck uniquecounter etexcmds atveryend auxhook hopatch hycolor pdfescape kvoptions ifplatform ifmtarg xkeyval keyval zapfding dingbat symbol cm cm-super cmextra cm-unicode knuth-lib latex-tools metafont mfware lm lm-math ec tex-gyre-math tex-gyre
geometry booktabs caption float setspace parskip titling titlesec tocloft fancyhdr fancyvrb enumitem changepage ragged2e multirow makecell bigfoot colortbl siunitx mathtools xfrac unicode-math microtype textcase url xurl hyperref bookmark listings algorithms algorithm2e algorithmicx ifoddpage relsize oberdiek epstopdf-pkg grfext adjustbox collectbox trimspaces ulem xspace cjk xcjk2uni xpatch xifthen ifthen xstring xcolor-solarized graphicxbox csquotes wrapfig tabularx etex-pkg catchfile xecolor tipa jknapltx rsfs xecjk footmisc environ filehook mathrsfs cases boondox circuitikz pgf pgfplots fp ms mathematical units fancybox mdwtools bibtex natbib cite apacite IEEEtran ieeetran acmart revtex elsarticle authblk preprint wasysym wasy marvosym bxcalc zref xltxtra standalone needspace translator hyphenat latex-amsmath etex expkv texlive-scripts kpathsea tobibind textpos pstricks-base texlive-common
ltxcmds latex-lab latex-base amscls-math thepdfnumber xetex-zhmCJK dvipdfmx latexconfig pdftex-def pdftex tex-ini-files tex hyphen-base xecjk geometry""".split()
skip=['cm-super','cm-unicode','boondox','acmart','texlive-scripts','pstricks-base','circuitikz','ec','tipa','mfware','metafont','tex-gyre']
lst+=['unicode-data','dehyph','tex-ini-files','latex-lab','generic','modes','tex-gyre','ltxkeys','hologo','ltablex','latexbug','stringenc','ltxcmds','ltxbase','ltxguide','ltxmisc','adobemapping','latex-firstaid','fancyvrb','listingsutf8','was','tools','ltxcmds','pdftexcmds','ltxkeys','mathalpha','luatexbase','ltxbase','ifptex','refcount','pdfmanagement-testphase','latex-tools','koma-script','epstopdf-pkg','xetexconfig','ltxcmds','ltxkeys','graphics-cfg','mptopdf','xetex-def','ltxmisc','pgf','uniquecounter','etexcmds','ltxcmds','etex','latex-firstaid','plain','hologo','graphics-def','mflogo','tools','graphics-cfg','import','subfiles','breqn','xstring','kvoptions','fancyhdr','pgfplots','everyshi','pdfescape','textcomp','hologo','mfnfss','listofitems','tabularray','newfloat','environ','zhmetrics','xltxtra','xetexconfig','anysize','filehook','oberdiek','latexconfig','pdftexcmds','latex-base','xkeyval','etoolbox','latex-lab','l3build','ltxcmds','latex2e','latexsym','adobemapping','glyphlist','bigintcalc','ltxcmds','tex-ini-files','texlive.infra']
files={};names={}
for pkg in dict.fromkeys(lst):
 if pkg in skip: continue
 p=base/'tlpkg/tlpobj'/(pkg+'.tlpobj')
 if not p.is_file():continue
 text=p.read_text()
 group=re.search('^runfiles [^\n]*\n((?: [^\n]+\n)+)',text,re.M)
 if not group:continue
 for line in group[1].splitlines():
    path=base/line.strip().split(' ')[0]
    name=path.name
    if not line.startswith((' texmf-dist/tex/',' texmf-dist/fonts/',' texmf-dist/bibtex/',' texmf-dist/dvipdfmx/')):continue
    if not path.is_file() or path.suffix in ('.afm','.mf','.lua','.pl','.pfm','.map') or 'context/' in line:continue
    if pkg=='adobemapping' and not ('Identity' in line or 'UniGB' in line):continue
    if path.name in ['language.def','language.dat','language.dat.lua','texmf.cnf','config.ps','generic.tex','texsys.cfg']:continue
    if name not in files:files[name]=path
    names[pkg]=text.split('catalogue-license ')[-1].splitlines()[0] if 'catalogue-license ' in text else 'TeX Live'
for name in ['tex-text.tec','hyphen.tex','pdftex.map','dvipdfmx.cfg','glyphlist.txt','pdfglyphlist.txt','unicode-letters.tex','UnicodeData.txt','GraphemeBreakProperty.txt','EastAsianWidth.txt','language.us','language.us.def','latex.ltx','xelatex.ini','hyphen.cfg','texsys.cfg','l3backend-xetex.def','color.cfg','graphics.cfg','ctex.cfg','pdftexconfig.tex','texmf.cnf','cmr10.tfm','cmr10.pfb','xetex.def','lmr10.pfb','cmex10.tfm','t1cmr.fd','t1enc.def','ot1cmr.fd','ot1enc.def','texnansi.enc','tex256.enc','fonttext.cfg','fontmath.cfg','preload.cfg','hyphen.cfg','hyphenex.tex','unicode-letters.def','texsys.cfg','load-unicode-xetex-classes.tex']:
 if name=='texmf.cnf':continue
 f=subprocess.run(['kpsewhich',name],capture_output=True,text=True).stdout.strip()
 if f and Path(f).is_file():files[name]=Path(f)
files['language.dat']=files['language.us']
files['language.def']=files['language.us.def']
files['tectonic-format-latex.tex']=b'\\input xelatex.ini\n'
extra=Path('extra')
if extra.is_dir():
 for f in extra.iterdir():files[f.name]=f
h=hashlib.sha256()
with zipfile.ZipFile('assets/tex.zip','w',compression=zipfile.ZIP_DEFLATED,compresslevel=3) as z:
 for name,f in sorted(files.items()):
    content=f.read_bytes() if type(f)!=bytes else f
    h.update(name.encode()+content)
    z.writestr(name,content)
 z.writestr('SHA256SUM',h.hexdigest()+'\n')
Path('assets/TeX-packages.txt').write_text('TeX Live 2025 · runtime files · https://www.tug.org/texlive/Contents/live/texmf-dist/doc/\n\n'+'\n'.join(k+'   '+v+'   https://ctan.org/pkg/'+k for k,v in sorted(names.items())))
print(len(files),h.hexdigest(),Path('assets/tex.zip').stat().st_size)
