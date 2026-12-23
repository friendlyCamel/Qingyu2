import re, os, sys, shutil, subprocess, tempfile, functools, threading
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
ASSETS=ROOT/'assets'
DATA=Path(os.environ.get("LOCALAPPDATA",str(ROOT/'tmp')))/"Qingyu2"
TERMS=DATA/"terms.txt"
HAN=re.compile(r"[\u3400-\u9fff\uf900-\ufaff]")
SPECIAL={c:'\\'+c for c in '&_#%{}$'}
SPECIAL.update({'\\':r'\textbackslash{}','~':r'\textasciitilde{}','^':r'\textasciicircum{}'})
def escape(s):
    return ''.join(SPECIAL.get(c,c) for c in s)
def write(path,raw):
    path=Path(path)
    path.parent.mkdir(parents=True,exist_ok=True)
    tmp=tempfile.NamedTemporaryFile(dir=path.parent,delete=False,prefix=".qy-",suffix=".tmp")
    name=Path(tmp.name)
    try:
        with tmp:tmp.write(raw if isinstance(raw,bytes) else raw.encode("utf-8"))
        os.replace(name,path)
    finally: name.unlink(missing_ok=True)

def pdfpath(path,english):
    return path.with_name(path.stem+('-en' if english else '')+'.pdf')

BASE={'引言':'Introduction','摘要':'Abstract','关键词':'Keywords','结论':'Conclusion','参考文献':'References','致谢':'Acknowledgments','相关工作':'Related Work','实验结果':'Experimental Results','从这里开始写作。':'Start writing here.'}
def glossary(sources):
    result=BASE.copy()
    def add(pair):
        if '=' not in pair:return
        key,val=map(str.strip,pair.split('=',1))
        if key and val and HAN.search(key): result[key]=val
    if TERMS.is_file():
        for line in TERMS.read_text(encoding='utf-8-sig').splitlines():
            if not line.startswith(('#','%')):add(line)
    for source in sources:
        for pair in re.findall(r'(?mi)^[ \t]*%[ \t]*!EN[ \t]+([^\r\n]+)',source):add(pair)
    return result

@functools.lru_cache(maxsize=1)
def engine():
    import sentencepiece, ctranslate2
    sp=sentencepiece.SentencePieceProcessor(model_proto=(ASSETS/'en/sentencepiece.model').read_bytes())
    t=ctranslate2.Translator("assets/en/model",device='cpu',compute_type="int8",intra_threads=3,inter_threads=1)
    return sp,t
@functools.lru_cache(maxsize=2048)
def infer(line):
    sp,t=engine()
    tokens=sp.encode(line,out_type=str)
    if len(tokens)>230:
        mid=len(line)//2
        marks=[i+1 for i,c in enumerate(line[:-1]) if c in '，、：。；！？ ' and abs(i-mid)<mid*0.65]
        pos=min(marks,key=lambda i:abs(i-mid)) if marks else mid
        return infer(line[:pos])+' '+infer(line[pos:])
    output=t.translate_batch([tokens],beam_size=4,max_decoding_length=390,repetition_penalty=1.06)[0]
    return ''.join(output.hypotheses[0]).replace('▁',' ').strip()

BLOCK=re.compile(
    r'\\begin\{(verbatim\*?|Verbatim\*?|lstlisting|minted|comment|filecontents\*?|math|displaymath|equation\*?|align(?:ed|at)?\*?|flalign\*?|gather\*?|multline\*?|eqnarray\*?|split)\}[\s\S]*?\\end\{\1\}'
    r'|\\verb\*?([^\s\w]).*?\2|\$\$[\s\S]*?\$\$|\\\[[\s\S]*?\\\]|%[^\n]*'
    r'|(?P<inline>\$(?:\\.|[^$\\])+\$|\\\([\s\S]*?\\\)|\\(?:ref|eqref|autoref|[cC]ref|pageref|nameref|cite\w*|url|path|texttt|si|num|gls)\*?(?:\[[^\]]*\])*\{[^{}]*\}|\\[%&#_$])'
    r'|\\(?:begin|end|label|includegraphics|include|input|subfile|includeonly|includepdf|bibliography\w*|addbibresource|graphicspath|href|hypertarget|hyperlink|bibitem|index|documentclass|usepackage|RequirePackage|LoadClass|set(?:CJK)?(?:main|sans|mono)font|fontspec|geometry|color|textcolor|pagecolor|colorbox|hypersetup|pagestyle|lstinputlisting)\*?\s*(?:\[[^\]]*\]\s*)*\{(?:[^{}]|\{[^{}]*\})*\}'
    r'|\\(?:[A-Za-z@]+\*?|.)|[{}&#]|\n[ \t]*\n|ZXQ\d+')
SLOT=re.compile(r'ZXQ(\d+)',re.I)
def translate(source,terms,cancel):
    term_re=re.compile('|'.join(re.escape(k) for k in sorted(terms,key=len,reverse=True)))
    def paragraph(s,items):
        if cancel.is_set():raise InterruptedError('已取消编译')
        if not HAN.search(s):return SLOT.sub(lambda m:items[int(m[1])],s) if items else s
        def hold(m):
            items.append(escape(terms[m[0]]))
            return ' ZXQ'+str(len(items)-1)+' '
        lead=s[:len(s)-len(s.lstrip())]
        trail=s[len(s.rstrip()):]
        value=s.strip()
        if value in terms:return lead+escape(terms[value])+trail
        value=term_re.sub(hold,value)
        value=re.sub(r'(?<=[\u3400-\u9fff])\s*\n\s*(?=[\u3400-\u9fff])','',value)
        value=re.sub(r'\s+',' ',value.replace('~',' ')).strip()
        def plain(v):
            if not HAN.search(v):return v
            out=infer(v.strip())
            if not out or HAN.search(out) or '<unk>' in out:raise ValueError('有一句未能可靠翻译，请缩短句子或在术语表指定译法。\n'+v[:130])
            return out
        if not items:return lead+escape(plain(value))+trail
        if HAN.search(value):
            converted=infer(value)
            converted=re.sub(r'Z\s*X\s*Q\s*(\d+)',r'ZXQ\1',converted,flags=re.I)
        else:converted=value
        if (sorted(int(m[1]) for m in SLOT.finditer(converted))!=list(range(len(items))) or HAN.search(converted) or '<unk>' in converted):
            parts=SLOT.split(value)
            converted=' '.join(('ZXQ'+v if i%2 else plain(v).strip()) for i,v in enumerate(parts) if v.strip())
        result=SLOT.sub(lambda m:items[int(m[1])],escape(converted))
        if not HAN.search(value):
            result=result.translate(str.maketrans({'。':'.','，':',','、':',','：':':','；':';','！':'!','？':'?'}))
        result=re.sub(r'\s+([.?!,:;])',r'\1',result)
        return lead+result.strip()+trail
    tokens=[]; acc=[]; items=[]; start=0
    for m in BLOCK.finditer(source):
        acc.append(source[start:m.start()])
        if m.group('inline'):
            acc.append('ZXQ'+str(len(items)))
            items.append(m[0])
        else:
            tokens.append(paragraph(''.join(acc),items))
            acc=[]; items=[]
            raw=m[0]
            if re.match(r'\\(?:documentclass|usepackage)\b',raw) and re.search(r'\{ctex(?:art|rep|book|beamer)?\}',raw) and 'scheme=' not in raw:
                raw=raw.replace('[','[scheme=plain,',1) if '[' in raw else raw.replace('{','[scheme=plain]{',1)
            tokens.append(raw)
        start=m.end()
    tokens.append(paragraph(''.join(acc)+source[start:],items))
    return ''.join(tokens)

REF=re.compile(r'\\(input|include|subfile|includegraphics|includepdf|bibliography|addbibresource|bibliographystyle|usepackage|documentclass|lstinputlisting)\*?\s*(?:\[[^\]]*\]\s*)*\{([^{}]+)\}')
def stage(src,content,folder,english,cancel):
    home=src.parent.resolve()
    sources={src.resolve():content}
    queue=[src.resolve()]
    paths=[home]
    while queue:
        f=queue.pop()
        body=re.sub(r'(?<!\\)%[^\n]*','',sources[f])
        for spec in re.findall(r'\\graphicspath\s*\{((?:\s*\{[^}]*\}\s*)+)\}',body):
            paths.extend(home/v for v in re.findall(r'\{([^}]*)\}',spec))
        for cmd,v in REF.findall(body):
            for a in (v.split(',') if cmd in ('bibliography','usepackage') else [v]):
                a=a.strip()
                if not a or '\\' in a or ':' in a or a.startswith('/'):continue
                tex=cmd in ('input','include','subfile')
                ext=['.tex'] if tex else {'documentclass':['.cls'],'usepackage':['.sty'],'bibliography':['.bib'],'bibliographystyle':['.bst'],'addbibresource':['.bib']}.get(cmd,['.pdf','.png','.jpg','.jpeg'])
                for base in dict.fromkeys([home,f.parent]+paths):
                    for suffix in ['']+ext:
                        path=(base/(a+suffix)).resolve()
                        if not path.is_relative_to(home) or not path.is_file():continue
                        if tex and path not in sources:
                            sources[path]=path.read_text(encoding="utf-8-sig")
                            queue.append(path)
                        elif not tex and path not in sources:
                            target=folder/path.relative_to(home)
                            target.parent.mkdir(parents=True,exist_ok=True)
                            shutil.copyfile(path,target)
                        break
                    else: continue
                    break
    terms=glossary(reversed(list(sources.values()))) if english else {}
    for path,body in sources.items():
        if english:body=translate(body,terms,cancel)
        target=folder/path.relative_to(home)
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_text(body,encoding="utf-8")
        if path==src.resolve():main=body
    return main

def compile_doc(src,source,english,progress=lambda s:None,cancel=None):
    cancel=cancel or threading.Event()
    DATA.mkdir(parents=True,exist_ok=True)
    env=os.environ.copy()
    env["TECTONIC_CACHE_DIR"]=str(DATA/"cache")
    (DATA/"cache").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="build-",dir=DATA) as temp:
        work=Path(temp)
        progress('正在离线翻译…' if english else '正在准备文稿…')
        main=stage(src,source,work,english,cancel)
        progress("正在排版，首次编译稍久…")
        exe=str(ROOT/'tectonic.exe') if sys.platform=='win32' else shutil.which('tectonic')
        try: bundle=os.path.relpath(ASSETS/'tex.zip',work)
        except ValueError:
            shutil.copyfile(ASSETS/'tex.zip',work/'qy-resources.zip')
            bundle='qy-resources.zip'
        cmd=[exe,'--color','never','--untrusted','-C','-b',bundle,'--keep-logs','./'+src.name]
        with subprocess.Popen(cmd,cwd=temp,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0)) as proc:
            for _ in range(600):
                if cancel.is_set():proc.kill();proc.wait();raise InterruptedError('已取消编译')
                try:
                    out=proc.communicate(timeout=.3)[0].decode("utf-8","replace")
                    break
                except subprocess.TimeoutExpired:pass
            else: proc.kill();proc.wait();raise TimeoutError('排版超过 3 分钟，请检查是否有循环引用。')
        log=work/src.with_suffix('.log').name
        if log.exists():out+='\n'+log.read_text(encoding='utf-8',errors='replace')
        pdf=work/src.with_suffix('.pdf').name
        if proc.returncode or not pdf.is_file() or not pdf.read_bytes().startswith(b'%PDF-'):
            raise RuntimeError(next((v for v in out.splitlines() if v.startswith('error:')),'排版失败，请检查源码。')+'\n\n'+out)
        if cancel.is_set():raise InterruptedError('已取消编译')
        raw=pdf.read_bytes()
        try:write(pdfpath(src,english),raw)
        except PermissionError as exc:raise OSError('无法写入 PDF，请关闭占用它的外部程序后再编译。') from exc
        return raw,main,out
