import os,sys,shutil,threading,uuid,traceback,json
from controls import *
from collaboration import Collaboration
from core import DATA,ASSETS,ROOT,TERMS,write,compile_doc,pdfpath
import pypdfium2 as pdf
from contextlib import closing

class Task(QThread):
    status=Signal(str)
    def __init__(self,path,text,english):
        super().__init__()
        self.path=path
        self.text=text
        self.english=english
        self.stop=threading.Event()
        self.result=None
        self.error=''
    def run(self):
        try:self.result=compile_doc(self.path,self.text,self.english,self.status.emit,self.stop)
        except Exception as exc:self.error=str(exc)+'\n'+traceback.format_exc()

class Window(QMainWindow):
    def __init__(self,testing=None):
        super().__init__()
        self.test=testing
        self.docs=testing or Path(QStandardPaths.writableLocation(QStandardPaths.DocumentsLocation))/'晴雨二号'
        self.prefs=(testing or DATA)/'preferences.json'
        self.docs.mkdir(exist_ok=True,parents=True)
        try: self.config=json.loads(self.prefs.read_text(encoding='utf-8'))
        except (ValueError,OSError):self.config={}
        self.path=self.job=self.raw=self.pdfpath=None
        self.queue=False
        self.log=self.english_source=''
        self.page=self.pages=0
        self.factor=1
        self.timer=QTimer(self,interval=1250,singleShot=True)
        self.timer.timeout.connect(self.compile)
        self.redraw=QTimer(self,interval=100,singleShot=True)
        self.redraw.timeout.connect(self.render)
        self.setStyleSheet(CSS)
        space=QApplication.primaryScreen().availableGeometry()
        self.setMinimumSize(min(925,space.width()-20),min(570,space.height()-55))
        self.resize(min(1360,space.width()-28),min(890,space.height()-65))
        self.editor=Editor()
        self.agent=button('AI 协作',lambda:self.collaboration.panel(),'tiny')
        self.agent.setMinimumWidth(94)
        self.collaboration=Collaboration(self)
        self.editor.setFocusPolicy(Qt.StrongFocus)
        self.editor.media.connect(self.insert_image)
        self.editor.cursorPositionChanged.connect(self.update_pos)
        self.editor.textChanged.connect(self.edited)
        self.editor.document().modificationChanged.connect(self.title)
        self.auto=QCheckBox('自动编译')
        self.auto.toggled.connect(self.toggle_auto)
        self.en=QCheckBox('中译英')
        self.en.setChecked(self.config.get('english',True))
        self.en.setToolTip('切换后立即编译，保留中文源码。英文版文件名以 -en.pdf 结尾。')
        self.en.toggled.connect(self.toggle_en)
        self.run=button('编译  Ctrl+R',self.runstop,'main')
        self.run.setMinimumWidth(max(130,self.run.fontMetrics().horizontalAdvance('编译  Ctrl+R')+52))
        self.label=QLabel('晴雨二号')
        self.label.setObjectName('brand')
        self.createMenus()
        toolbar=line(self.label,button('新建',self.new),button('打开',self.open),button('保存',self.save),
                     '│',button('图片',self.insert_image),self.menuButton('公式',FORMULAS),
                     button('表格',lambda:table(self)),self.menuButton('格式',STYLES),None,
                     self.en,self.auto,self.run)
        toolbar.setObjectName("bar")
        self.name=QLabel()
        self.name.setObjectName('meta')
        self.findbox=QLineEdit()
        self.findbox.setPlaceholderText("查找")
        self.findbox.returnPressed.connect(self.search)
        self.repl=QLineEdit()
        self.repl.setPlaceholderText("替换为")
        self.findbar=line(self.findbox,self.repl,button('下一个',self.search),button('替换',self.replace),button('×',self.find_end))
        self.findbar.hide()
        self.pager=QLabel('—')
        self.pdftitle=QLabel('PDF 预览')
        self.pdftitle.setObjectName('meta')
        self.zoom=button('适宽',self.fit,'tiny')
        self.image=QLabel('编译后在这里查看 PDF')
        self.image.setAlignment(Qt.AlignCenter)
        self.viewer=QScrollArea()
        self.viewer.setObjectName('preview')
        self.viewer.setAlignment(Qt.AlignHCenter|Qt.AlignTop)
        self.viewer.setWidget(self.image)
        self.viewer.viewport().installEventFilter(self)
        self.split=QSplitter(Qt.Horizontal)
        left=line(self.name,None,button('查找',self.find,'tiny'))
        right=line(self.pdftitle,None,button('‹',lambda:self.turn(-1),'tiny'),self.pager,button('›',lambda:self.turn(1),'tiny'),
                   button('−',lambda:self.scale(.8),'tiny'),self.zoom,button('+',lambda:self.scale(1.25),'tiny'),
                   button('导出',self.export,'tiny'))
        for head in left,right:head.setObjectName('head')
        self.split.addWidget(column(left,self.findbar,self.editor))
        self.split.addWidget(column(right,self.viewer))
        self.split.setSizes([650,670])
        self.split.setChildrenCollapsible(False)
        self.setCentralWidget(column(toolbar,self.split))
        self.status=QLabel()
        self.pos=QLabel()
        self.statusBar().addWidget(self.status,1)
        for w in (self.pos,self.agent,button('日志',self.logs,'tiny'),button('文稿位置',self.reveal,'tiny'),button('帮助',self.help,'tiny')):
            self.statusBar().addPermanentWidget(w)
        path=Path(self.config.get('last',''))
        if not self.test and len(sys.argv)>1 and sys.argv[1].lower().endswith('.tex'):path=Path(sys.argv[1])
        if not path.is_file() or not self.load(path):
            sample=self.docs/'中英文示例'
            if not sample.exists():shutil.copytree(ASSETS/'sample',sample)
            if not (sample/'main.tex').is_file():sample=self.demo_copy()
            if not self.load(sample/'main.tex'):self.load(self.demo_copy()/'main.tex')
        self.editor.setFocus()
        if not self.test:self.collaboration.start()
    def demo_copy(self):
        folder=self.docs/('中英文示例-'+uuid.uuid4().hex[:5])
        shutil.copytree(ASSETS/'sample',folder)
        return folder
    def createMenus(self):
        def add(menu,title,fn,shortcut=None):
            a=menu.addAction(title)
            if shortcut:a.setShortcut(QKeySequence(shortcut))
            a.triggered.connect(lambda *_:fn())
        f=self.menuBar().addMenu('文件')
        add(f,'新建文稿',self.new,'Ctrl+N')
        add(f,'打开 TeX…',self.open,'Ctrl+O')
        self.recent=f.addMenu('最近打开')
        self.recent.aboutToShow.connect(self.recent_files)
        add(f,'保存',self.save,'Ctrl+S')
        add(f,'导出 PDF…',self.export,'Ctrl+Shift+E')
        add(f,'打开文稿文件夹',self.reveal)
        add(f,'退出',self.close,'Ctrl+Q')
        e=self.menuBar().addMenu('编辑')
        for title,fn,key in [('撤销',self.editor.undo,None),('重做',self.editor.redo,None),('剪切',self.editor.cut,None),('复制',self.editor.copy,None),('粘贴',self.editor.paste,None),('全选',self.editor.selectAll,None),('查找和替换',self.find,'Ctrl+F'),('跳转到行',self.jump,'Ctrl+L'),('切换注释',self.editor.comment,'Ctrl+/')]:add(e,title,fn,key)
        i=self.menuBar().addMenu('插入')
        add(i,'图片…',self.insert_image,'Ctrl+Shift+I')
        add(i,'表格…',lambda:table(self),'Ctrl+Shift+T')
        for title,text in {**FORMULAS,**STYLES}.items():add(i,title,lambda t=text:self.editor.insert(t))
        c=self.menuBar().addMenu('编译')
        add(c,'编译并更新 PDF',self.compile,'Ctrl+R')
        add(c,'查看英文源码',lambda:self.textdoc('上次编译的英文主文件',self.english_source or '开启中译英并编译后，可在这里复制英文 TeX。'))
        add(c,'中英术语表…',self.terms)
        add(c,'查看日志',self.logs,'Ctrl+Shift+L')
        ai=self.menuBar().addMenu('AI 协作')
        add(ai,'连接与审阅…',self.collaboration.panel,'Ctrl+Shift+K')
        add(ai,'停止共享',self.collaboration.reset)
        ai.addSeparator()
        for index,title in enumerate(['复制 Codex 命令','复制 Claude Code 命令','复制 MCP JSON']):
            add(ai,title,lambda i=index:self.collaboration.copy_config(i))
        h=self.menuBar().addMenu('帮助')
        add(h,'使用说明',self.help,'F1')
        add(h,'关于晴雨二号',lambda:self.textdoc('晴雨二号  1.3.0',(ROOT/'NOTICE.txt').read_text(encoding='utf-8')))
    def recent_files(self):
        self.recent.clear()
        for v in self.config.get('recent',[]):
            if Path(v).exists():self.recent.addAction(v,lambda checked=False,p=v:self.allowed() and self.load(Path(p)))
        self.recent.addAction('清空列表',self.clear_recent)
    def clear_recent(self):
        self.config['recent']=[]
        self.config['last']=''
        self.store()
    def store(self):
        self.config['english']=self.en.isChecked()
        try:write(self.prefs,json.dumps(self.config,ensure_ascii=False))
        except OSError as exc:self.say(str(exc),True)
    def menuButton(self,name,items):
        b=button(name+' ▾')
        m=QMenu(b)
        for title,s in items.items():
            m.addAction(title,lambda checked=False,t=s:self.editor.insert(t))
        b.setMenu(m)
        return b
    def say(self,s,error=False):
        self.status.setStyleSheet('padding:4px 8px;color:'+('#b03e27' if error else '#14675e'))
        self.status.setText(s[:57]+'…' if len(s)>58 else s)
        self.status.setToolTip(s[:500])
    def title(self,*args):
        if not self.path:return
        name=self.path.parent.name+' / '+self.path.name
        self.setWindowTitle(('● ' if self.editor.document().isModified() else '')+name+'  —  晴雨二号')
        self.name.setText('TeX    '+(name if len(name)<28 else '…'+name[-26:]))
        self.name.setToolTip(str(self.path))
    def allowed(self):
        if self.job:
            self.say('请先等待编译完成，或点击停止。')
            return False
        if not self.editor.document().isModified():return True
        action=QMessageBox.question(self,'晴雨二号','要保存当前文稿的修改吗？',QMessageBox.Save|QMessageBox.Discard|QMessageBox.Cancel)
        return action==QMessageBox.Discard or (action==QMessageBox.Save and self.save())
    def closeEvent(self,e):
        if not self.allowed():e.ignore()
        else:self.timer.stop();self.collaboration.stop();e.accept()
    def load(self,path):
        try:
            raw=path.read_bytes()
            s=raw.decode('utf-8-sig').replace('\r\n','\n').replace('\r','\n')
        except (OSError,UnicodeError) as e:
            QMessageBox.warning(self,'无法打开 UTF-8 文稿',str(e));return False
        self.timer.stop()
        self.auto.setChecked(False)
        self.collaboration.reset()
        self.path=path.resolve()
        self.disk_bytes=raw
        self.crlf=b'\r\n' in raw
        self.bom=raw.startswith(b'\xef\xbb\xbf')
        self.editor.setPlainText(s)
        self.editor.document().setModified(False)
        self.title()
        self.update_pos()
        self.config['last']=str(self.path)
        self.config['recent']=list(dict.fromkeys([str(self.path)]+self.config.get('recent',[])))[:10]
        self.store()
        self.raw=self.pdfpath=None
        self.english_source=self.log=''
        self.page=self.pages=0
        self.pager.setText('—')
        self.pdftitle.setText('PDF 预览')
        self.image.setText('按 Ctrl+R 编译文稿')
        self.image.adjustSize()
        for mode in [self.en.isChecked(),not self.en.isChecked()]:
            path=pdfpath(self.path,mode)
            if path.is_file():
                try:self.preview(path.read_bytes(),path);break
                except Exception:pass
        self.say('已打开 UTF-8 文稿，按 Ctrl+R 编译'+('英文版' if self.en.isChecked() else '原文版'))
        return True
    def open(self):
        if not self.allowed():return
        v,_=QFileDialog.getOpenFileName(self,'打开文稿',str(self.docs),'LaTeX (*.tex)')
        if v:self.load(Path(v))
    def new(self):
        if not self.allowed():return
        d,l=dialog(self,'新建文稿')
        name=QLineEdit('未命名文稿')
        name.selectAll()
        template=QComboBox()
        template.addItems(['空白文稿','中英文示例'])
        l.addRow('名称',name);l.addRow('模板',template)
        l.addRow(QLabel('保存到  '+str(self.docs)))
        if not accept(d,l):return
        title=name.text().strip()
        if not title or re.search(r'[\\/:*?"<>|]|[. ]$',title) or len(title)>100:
            QMessageBox.warning(self,'名称不可用','请使用有效的文件夹名称。');return
        folder=self.docs/title
        try:
            if template.currentIndex():shutil.copytree(ASSETS/'sample',folder)
            else:
                folder.mkdir()
                (folder/'figures').mkdir()
                write(folder/'main.tex',(ASSETS/'blank.tex').read_text(encoding='utf-8').replace('__TITLE__',escape(title)))
        except OSError as e:
            QMessageBox.warning(self,'无法创建文稿',str(e));return
        self.load(folder/'main.tex')
        self.editor.find('从这里开始写作。')
        self.editor.setFocus()
    def disk_current(self):
        try:return self.path.read_bytes()==self.disk_bytes
        except OSError:return False
    def save(self):
        if not self.disk_current():
            self.auto.setChecked(False)
            self.collaboration.reset()
            QMessageBox.warning(self,'外部文件发生变化','已停止保存和共享。请先复制需要保留的编辑内容，再重新打开磁盘上的文稿进行核对。')
            return False
        try:
            if self.editor.document().isModified():
                text=self.editor.toPlainText()
                if self.crlf:text=text.replace('\n','\r\n')
                raw=text.encode('utf-8-sig' if self.bom else 'utf-8')
                write(self.path,raw)
                self.disk_bytes=raw
                self.editor.document().setModified(False)
            self.say('源码已保存')
            return True
        except OSError as e:QMessageBox.warning(self,'无法保存',str(e));return False
    def edited(self):
        self.collaboration.changed()
        if self.auto.isChecked():self.timer.start()
    def toggle_auto(self,on):
        if on:self.timer.start()
        else:self.timer.stop()
    def toggle_en(self,on):
        self.store();self.compile()
    def update_pos(self):
        c=self.editor.textCursor()
        self.pos.setText(f'第 {c.blockNumber()+1} 行   第 {c.positionInBlock()+1} 列     UTF-8')
    def runstop(self):
        if self.job:
            self.queue=False
            self.timer.stop()
            self.job.stop.set()
            self.say('正在停止…')
        else:self.compile()
    def compile(self):
        self.timer.stop()
        if self.editor.composing:
            if self.auto.isChecked():self.timer.start()
            return
        if self.job:self.queue=True;return
        if not self.save():return
        self.run.setText('停止编译')
        self.job=Task(self.path,self.editor.toPlainText(),self.en.isChecked())
        self.job.status.connect(self.say)
        self.job.finished.connect(self.finished)
        self.job.start()
    def finished(self):
        job=self.job
        self.job=None
        self.run.setText('编译  Ctrl+R')
        self.collaboration.build=('success' if job.result else 'failed') if job.text==self.editor.toPlainText() else 'idle'
        if job.result:
            raw,body,self.log=job.result
            if job.english:self.english_source=body
            try:
                self.preview(raw,pdfpath(self.path,job.english))
                self.say(('已更新 '+self.pdfpath.name)+('，新修改待编译' if self.editor.document().isModified() else ''))
            except Exception as e:self.say('已生成 PDF，预览失败 '+str(e),True)
        else:
            self.log=job.error
            self.say(job.error.splitlines()[0]+'   ·   查看日志',True)
        job.deleteLater()
        if self.queue:self.queue=False;self.compile()
    def preview(self,raw,path):
        with closing(pdf.PdfDocument(raw)) as doc:pages=len(doc)
        if not pages:raise ValueError('空白 PDF')
        self.pages=pages
        self.page=min(self.page,pages-1)
        self.pdfpath=path
        self.raw=raw
        self.pdftitle.setText('PDF  ·  '+('英文版' if path==pdfpath(self.path,True) else '原文版'))
        self.pdftitle.setToolTip(str(path))
        self.render()
    def eventFilter(self,obj,e):
        if e.type()==QEvent.Resize and obj==self.viewer.viewport():self.redraw.start()
        return super().eventFilter(obj,e)
    def render(self):
        if not self.raw:return
        with closing(pdf.PdfDocument(self.raw)) as doc:
            page=doc[self.page]
            w=max(160,self.viewer.viewport().width()-32)
            dpi=self.devicePixelRatioF()
            scale=min(w*self.factor*dpi/page.get_width(),4200/max(page.get_size()))
            bmp=page.render(scale=scale,rev_byteorder=True,prefer_bgrx=True)
            im=QImage(bytes(bmp.buffer),bmp.width,bmp.height,bmp.stride,QImage.Format_RGBX8888).copy()
            pix=QPixmap.fromImage(im)
            pix.setDevicePixelRatio(dpi)
            self.image.setPixmap(pix)
            self.image.setMargin(10)
            self.image.adjustSize()
            self.pager.setText(f'{self.page+1} / {self.pages}')
            self.zoom.setText('适宽' if self.factor==1 else f'{self.factor:.0%}')
            bmp.close();page.close()
    def turn(self,step):
        if 0<=self.page+step<self.pages:
            self.page+=step;self.render()
            self.viewer.verticalScrollBar().setValue(0)
    def scale(self,s):
        self.factor=max(.5,min(3,self.factor*s))
        self.render()
    def fit(self):self.factor=1;self.render()
    def export(self):
        if not self.raw:self.say('请先编译文稿。');return
        path,_=QFileDialog.getSaveFileName(self,'另存 PDF',str(self.pdfpath.with_name(self.pdfpath.stem+'-副本.pdf')),'PDF (*.pdf)')
        if path:
            try:write(Path(path).with_suffix('.pdf'),self.raw);self.say('已导出 PDF')
            except OSError as e:QMessageBox.warning(self,'无法导出',str(e))
    def reveal(self):QDesktopServices.openUrl(QUrl.fromLocalFile(str(self.path.parent)))
    def insert_image(self,value=None):
        if value is None:
            path,_=QFileDialog.getOpenFileName(self,'插入图片',str(self.path.parent),'图片 (*.png *.jpg *.jpeg *.pdf)')
            if not path:return
            value=Path(path)
        if isinstance(value,Path) and value.suffix.lower()=='.tex':
            if self.allowed():self.load(value)
            return
        ext=value.suffix.lower() if isinstance(value,Path) else '.png'
        if ext not in ('.jpg','.jpeg','.pdf','.png'):self.say('支持 PNG、JPEG、PDF 图片。',True);return
        name='figures/fig-'+uuid.uuid4().hex[:10]+ext
        target=self.path.parent/name
        try:
            target.parent.mkdir(exist_ok=True)
            if isinstance(value,Path):shutil.copyfile(value,target)
            elif not value.save(str(target)):raise OSError('保存图片失败')
        except OSError as e:QMessageBox.warning(self,'无法插入图片',str(e));return
        self.editor.insert('\n'+r'''\begin{figure}[htbp]
  \centering
  \includegraphics[width=0.72\linewidth]{'''+name+r'''}
  \caption{图片说明}
\end{figure}
''')
    def find(self):
        self.findbar.show()
        self.findbox.setText(self.editor.textCursor().selectedText())
        self.findbox.setFocus()
        self.findbox.selectAll()
    def find_end(self):self.findbar.hide();self.editor.setFocus()
    def search(self):
        s=self.findbox.text()
        if s and not self.editor.find(s):
            self.editor.moveCursor(QTextCursor.Start)
            if not self.editor.find(s):self.say('没有找到匹配的文字。')
    def replace(self):
        if self.findbox.text() and self.editor.textCursor().selectedText().casefold()==self.findbox.text().casefold():
            self.editor.insertPlainText(self.repl.text())
        self.search()
    def jump(self):
        n,ok=QInputDialog.getInt(self,'跳转','行号',1,1,self.editor.blockCount())
        if ok:
            self.editor.setTextCursor(QTextCursor(self.editor.document().findBlockByNumber(n-1)))
            self.editor.centerCursor()
    def logs(self):self.textdoc('编译日志',self.log or '按 Ctrl+R 编译文稿。')
    def terms(self):
        s=TERMS.read_text(encoding='utf-8-sig') if TERMS.is_file() else '# 每行填写一组术语，例如\n# 晴雨二号 = Qingyu Two\n'
        self.textdoc('中英术语表',s,True)
    def help(self):self.textdoc('晴雨二号  ·  使用说明',(ROOT/'guide.txt').read_text(encoding='utf-8'))
    def textdoc(self,title,text,edit=False):
        d=QDialog(self)
        d.setWindowTitle(title)
        d.resize(760,560)
        l=QVBoxLayout(d)
        area=QPlainTextEdit()
        area.setPlainText(text)
        area.setReadOnly(not edit)
        l.addWidget(area)
        if edit:l.addWidget(button('保存术语表',d.accept,'main'))
        else:l.addWidget(button('关闭',d.reject))
        if d.exec() and edit:
            write(TERMS,area.toPlainText())
            self.say('已保存术语表，下次编译时生效。')
