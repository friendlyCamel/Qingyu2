# friendlyCamel-2026-12-21
import os, sys, traceback, ctypes
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
os.chdir(ROOT)
sys.path.insert(0,str(ROOT/'app'))
testing='--self-test' in sys.argv
report=Path(os.environ.get('LOCALAPPDATA',ROOT/'tmp'))/'Qingyu2'
report.mkdir(exist_ok=True,parents=True)
def error(t,v,tb):
    message=''.join(traceback.format_exception(t,v,tb))
    (report/'error.log').write_text(message,encoding='utf-8')
    if sys.stderr:print(message,file=sys.stderr)
    if sys.platform=='win32' and not testing:
        ctypes.windll.user32.MessageBoxW(None,'操作未完成。请查看错误日志。\n'+str(report/'error.log')+'\n\n'+str(v)[:400],'晴雨二号',16)
sys.excepthook=error
if sys.platform=='win32':
    ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID('Qingyu2.LaTeX')
    dirs=[ROOT/v for v in ('.','PySide6','shiboken6','ctranslate2','numpy.libs','pypdfium2_raw')]
    handles=[os.add_dll_directory(str(v)) for v in dirs if v.is_dir()]
    os.environ["QT_PLUGIN_PATH"]=str(ROOT/"PySide6/plugins")
    os.environ["QT_QPA_PLATFORM_PLUGIN_PATH"]=str(ROOT/"PySide6/plugins/platforms")
    os.environ['QT_QPA_PLATFORM']='offscreen' if testing else 'windows'
    if sys.stdout is None:sys.stdout=open(os.devnull,'w',encoding="utf-8")
    if sys.stderr is None:sys.stderr=sys.stdout
from PySide6.QtCore import QTranslator,QLibraryInfo
from PySide6.QtWidgets import QApplication
from PySide6.QtGui import QIcon,QFont
import core
app=QApplication(['晴雨二号'])
app.setApplicationName("晴雨二号")
app.setOrganizationName("Qingyu2")
app.setWindowIcon(QIcon(str(ROOT/'qingyu.ico')))
app.setStyle("Fusion")
if sys.platform=='win32':app.setFont(QFont("Microsoft YaHei UI",10))
lang=QTranslator()
if lang.load(str(ROOT/'PySide6/translations/qtbase_zh_CN.qm')):app.installTranslator(lang)
from window import Window
if testing:
    import tempfile,shutil
    check=report/'check.log'
    def record(value):
        with check.open('a',encoding='utf-8') as f:f.write(value+'\n')
    check.write_text('晴雨二号 1.3.0\n',encoding='utf-8')
    with tempfile.TemporaryDirectory(dir=report) as td:
        core.DATA=Path(td)
        core.TERMS=core.DATA/'terms.txt'
        ui=Window(Path(td)/'测试 文稿')
        ui.show()
        app.processEvents()
        assert ui.raw and ui.editor.toPlainText() and ui.pages
        record('GUI + PDF preview OK')
        from agent_check import verify
        verify(ui,app)
        record('MCP IPC, consent, selection, rejection, undo, expiration, conflict and document switch OK')
        src=ui.path.with_name("测试 文稿.tex")
        text=ui.editor.toPlainText().replace(r'\end{document}',r'\input{章节}'+'\n'+r'\end{document}')
        core.write(src,text)
        core.write(src.parent/"章节.tex",'% !EN 晴雨二号 = Qingyu Two\n晴雨二号\n\n我们使用实验数据验证了这个模型。\n')
        for mode in (False,True):
            raw,body,log=core.compile_doc(src,text,mode,record)
            assert raw.startswith(b'%PDF-') and r'\label{eq:motion}' in body and r'\includegraphics' in body
            assert (r'\section{五个时刻的位置}' in body)!=mode
            if mode:
                sentence=core.infer('我们使用实验数据验证了这个模型。')
                assert sentence and not core.HAN.search(sentence)
                record('Translation OK '+sentence)
            ui.preview(raw,core.pdfpath(src,mode))
            app.processEvents()
            record(str(mode)+' OK '+str(len(raw)))
        old=raw
        raw,body,log=core.compile_doc(src,text.replace('Physics Notebook','Physics Lab'),True,record)
        assert raw!=old and core.pdfpath(src,True).read_bytes()==raw
        try:core.compile_doc(src,text.replace(r'\end{document}',r'\qybogus\end{document}'),True)
        except RuntimeError:pass
        else:raise ValueError("Expected error")
        assert src.read_text(encoding='utf-8')==text and core.pdfpath(src,True).read_bytes()==raw
        record('Replace + recovery + unchanged source OK')
        ui.close()
        record("PASS")
    sys.exit(0)
window=Window()
window.show()
sys.exit(app.exec())
