from PySide6.QtCore import *
from PySide6.QtGui import *
from PySide6.QtWidgets import *
import re
from pathlib import Path
from core import escape

class Syntax(QSyntaxHighlighter):
    def highlightBlock(self,text):
        for pattern,color in [
            (r'[{}&]','#a35325'),(r'\\(?:[a-zA-Z@]+|.)','#0a766e'),
            (r'\\(?:section|subsection|chapter|title|author|caption)\*?','#7d4c9b'),
            (r'\$(?:\\.|[^$\\])+\$','#9a4d18'),(r'(?<!\\)%.*','#768b85')]:
            for m in re.finditer(pattern,text):
                self.setFormat(len(text[:m.start()].encode('utf-16-le'))//2,len(m[0].encode('utf-16-le'))//2,QColor(color))

class Numbers(QWidget):
    def paintEvent(self,event):
        editor=self.parent()
        block=editor.firstVisibleBlock()
        p=QPainter(self)
        p.fillRect(self.rect(),QColor('#f7f9f9'))
        p.setFont(editor.font())
        while block.isValid():
            y=int(editor.blockBoundingGeometry(block).translated(editor.contentOffset()).top())
            if y>self.height():break
            p.setPen(QColor('#15766e' if block==editor.textCursor().block() else '#94a3a6'))
            p.drawText(0,y,self.width()-10,editor.fontMetrics().height(),Qt.AlignRight|Qt.AlignVCenter,str(block.blockNumber()+1))
            block=block.next()
        p.end()

class Editor(QPlainTextEdit):
    media=Signal(object)
    composing=False
    def inputMethodEvent(self,event):
        self.composing=bool(event.preeditString())
        super().inputMethodEvent(event)
    def __init__(self):
        super().__init__()
        font=QFont('Consolas',12)
        font.setStyleHint(QFont.Monospace)
        self.setFont(font)
        self.setTabStopDistance(self.fontMetrics().horizontalAdvance(' ')*2)
        self.setObjectName('editor')
        self.numbers=Numbers(self)
        self.updateRequest.connect(lambda *_:self.numbers.update())
        self.cursorPositionChanged.connect(self.highlight)
        self.syntax=Syntax(self.document())
        self.document().setDocumentMargin(12)
        self.setViewportMargins(54,0,0,0)
        self.highlight()
    def resizeEvent(self,e):
        super().resizeEvent(e)
        self.numbers.setGeometry(0,0,54,self.height())
    def highlight(self):
        line=QTextEdit.ExtraSelection()
        line.format.setBackground(QColor('#eff8f6'))
        line.format.setProperty(QTextFormat.FullWidthSelection,True)
        line.cursor=self.textCursor()
        line.cursor.clearSelection()
        self.setExtraSelections([line])
        self.numbers.update()
    def canInsertFromMimeData(self,m):
        return m.hasImage() or m.hasUrls() or super().canInsertFromMimeData(m)
    def insertFromMimeData(self,m):
        if m.hasUrls() and any(v.isLocalFile() for v in m.urls()):
            for v in m.urls():
                if v.isLocalFile():self.media.emit(Path(v.toLocalFile()))
        elif m.hasImage() and not m.hasText():self.media.emit(m.imageData())
        else:super().insertFromMimeData(m)
    def insert(self,pattern):
        c=self.textCursor()
        c.insertText(pattern.replace('«',c.selectedText().replace('\u2029','\n') or '文字'))
        self.setTextCursor(c)
        self.setFocus()
    def comment(self):
        c=self.textCursor()
        first=self.document().findBlock(c.selectionStart())
        last=self.document().findBlock(max(c.selectionStart(),c.selectionEnd()-1))
        c.setPosition(first.position())
        c.setPosition(last.position()+last.length()-1,QTextCursor.KeepAnchor)
        lines=c.selectedText().split('\u2029')
        remove=all(s.startswith('%') for s in lines)
        c.insertText('\n'.join((re.sub('^% ?','',s) if remove else '% '+s) for s in lines))
        self.setTextCursor(c)

def button(text,fn=None,kind=''):
    b=QPushButton(text)
    b.setCursor(Qt.PointingHandCursor)
    b.setObjectName(kind)
    if fn is not None:b.clicked.connect(lambda checked=False:fn())
    return b
def line(*widgets):
    w=QWidget()
    l=QHBoxLayout(w)
    l.setContentsMargins(10,6,10,6)
    l.setSpacing(5)
    for v in widgets:
        if v is None:l.addStretch()
        elif isinstance(v,str):l.addWidget(QLabel(v))
        else:l.addWidget(v)
    return w
def column(*widgets):
    w=QWidget()
    l=QVBoxLayout(w)
    l.setContentsMargins(0,0,0,0)
    l.setSpacing(0)
    for v in widgets:l.addWidget(v,1 if isinstance(v,(QAbstractScrollArea,QSplitter)) else 0)
    return w
def dialog(owner,name):
    d=QDialog(owner)
    d.setWindowTitle(name)
    d.setMinimumWidth(365)
    l=QFormLayout(d)
    l.setContentsMargins(20,16,20,16)
    l.setSpacing(12)
    return d,l
def accept(d,l):
    controls=QDialogButtonBox(QDialogButtonBox.Ok|QDialogButtonBox.Cancel)
    controls.button(QDialogButtonBox.Ok).setText('确定')
    controls.button(QDialogButtonBox.Cancel).setText('取消')
    controls.accepted.connect(d.accept)
    controls.rejected.connect(d.reject)
    l.addRow(controls)
    return d.exec()==QDialog.Accepted

def table(owner):
    d,l=dialog(owner,'插入表格')
    rows,cols=QSpinBox(),QSpinBox()
    for control,limit in [(rows,200),(cols,25)]:
        control.setRange(1,limit);control.setValue(3)
    data=[v.split('\t') for v in QApplication.clipboard().text().strip('\r\n').splitlines()]
    check=QCheckBox('使用剪贴板中的 Excel 数据，首行为表头')
    check.setEnabled(bool(data and len(data[0])>1))
    for control in (rows,cols):check.toggled.connect(control.setDisabled)
    l.addRow('数据行数',rows)
    l.addRow('列数',cols)
    l.addRow(check)
    if not accept(d,l):return
    if check.isChecked():
        n=max(map(len,data))
        data=[[escape(cell) for cell in row]+['']*(n-len(row)) for row in data]
    else:
        n=cols.value()
        data=[['列 '+str(i+1) for i in range(n)]]+[['0']*n for _ in range(rows.value())]
    text=['  '+' & '.join(row)+r' \\' for row in data]
    text.insert(1,r'  \midrule')
    owner.editor.insert('\n'+r'''\begin{table}[htbp]
  \centering
  \caption{表格标题}
  \begin{tabular}{'''+('l'+'c'*(n-1))+'}\n  \\toprule\n'+'\n'.join(text)+'\n'+r'''  \bottomrule
  \end{tabular}
\end{table}
''')
FORMULAS={'行内公式':r'$E=mc^2$','独立公式':r'\[ a^2+b^2=c^2 \]','编号公式':'\n\\begin{equation}\n  f(x)=ax+b\n\\end{equation}\n','矩阵':r'\[ \begin{pmatrix}a & b \\ c & d\end{pmatrix} \]','分式':r'\frac{a}{b}','积分':r'\int_0^1 x^2\,dx','求和':r'\sum_{i=1}^{n} x_i'}
STYLES={'节标题':r'\section{«}','小节标题':r'\subsection{«}','加粗':r'\textbf{«}','斜体':r'\emph{«}','脚注':r'\footnote{«}','项目列表':'\n\\begin{itemize}\n  \\item «\n\\end{itemize}\n','编号列表':'\n\\begin{enumerate}\n  \\item «\n\\end{enumerate}\n'}
CSS="""
QMainWindow,QDialog,QMenuBar,QMenu,QWidget#bar{background:#fff;color:#263b3f}
QLabel,QCheckBox{color:#354d51}
QLabel#brand{font-weight:700;font-size:17px;color:#095f59;padding-right:12px}
QLabel#meta{font-weight:600;color:#33645f}
QPushButton,QToolButton{color:#203e40;background:transparent;border:1px solid transparent;border-radius:5px;padding:6px 9px}
QPushButton:hover,QToolButton:hover,QMenu::item:selected{background:#e2f2ef;color:#065952}
QPushButton:disabled{color:#a0aaaa}
QPushButton::menu-indicator{image:none}
QPushButton#main{background:#0b7067;color:#fff;font-weight:600;padding:8px 17px}
QPushButton#main:hover{background:#075b54}
QPushButton#tiny{padding:3px 7px;font-weight:600;color:#355b60}
QPlainTextEdit#editor{border:none;background:white;color:#253b44;selection-background-color:#addfd6;selection-color:#132d31}
QLineEdit,QSpinBox,QComboBox{padding:5px;border-radius:4px;border:1px solid #c7d5d6;background:white;color:#17353c}
QSplitter::handle{background:#dbe4e4;width:3px}
QWidget#head{background:#f4f8f8;border-top:1px solid #dae3e4;border-bottom:1px solid #dae3e4}
QMenu{padding:5px;border:1px solid #dde4e4}
QMenu::item{padding:6px 25px 6px 15px}
QStatusBar{background:#f6f9f9;border-top:1px solid #dae3e4}
QStatusBar::item{border:none}
QScrollArea#preview{background:#e1e8e8;border:none}
"""
