import json, time, uuid
from PySide6.QtCore import Qt,QTimer,QObject
from PySide6.QtGui import QTextCursor
from PySide6.QtWidgets import (QApplication,QDialog,QVBoxLayout,QHBoxLayout,QLabel,QPlainTextEdit,QPushButton)
from PySide6.QtNetwork import QLocalServer
from mcp_bridge import ENDPOINT,MAX_PACKET,BASE,valid,pack

def units(s):
    return len(s.encode('utf-16-le'))//2

class Collaboration(QObject):
    """All authorization and edits are checked on the GUI thread."""
    def __init__(self,desk):
        super().__init__(desk)
        self.desk=desk
        self.server=QLocalServer(self)
        self.server.setSocketOptions(QLocalServer.UserAccessOption)
        self.server.newConnection.connect(self.accept_connection)
        self.timer=QTimer(self,interval=5000)
        self.timer.timeout.connect(self.expire)
        self.owner=self.last_owner=''
        self.applying=False
        self.last='none'
        self.reset()

    def start(self,name=ENDPOINT):
        if not self.server.listen(name):
            self.desk.agent.setText('协作不可用')
            return False
        self.timer.start()
        return True

    def stop(self):
        self.reset()
        self.timer.stop()
        self.server.close()

    def accept_connection(self):
        while self.server.hasPendingConnections():
            socket=self.server.nextPendingConnection()
            socket.setReadBufferSize(MAX_PACKET+1)
            socket.disconnected.connect(socket.deleteLater)
            timeout=QTimer(socket,interval=5000,singleShot=True)
            timeout.timeout.connect(lambda s=socket:s.abort())
            timeout.start()
            socket.readyRead.connect(lambda s=socket:self.reply(s))
            if socket.bytesAvailable():self.reply(socket)

    def reply(self,socket):
        if socket.bytesAvailable()>MAX_PACKET:socket.abort();return
        if not socket.canReadLine():return
        socket.readyRead.disconnect()
        try:
            packet=json.loads(bytes(socket.readLine(MAX_PACKET)))
            response=self.receive(packet)
        except (ValueError,TypeError,AttributeError,RecursionError,UnicodeError):
            response={'error':'invalid_request'}
        socket.write(pack(response))
        socket.flush()
        socket.disconnectFromServer()

    def refresh(self):
        title='待审建议' if self.pending else {'pending':'连接请求','off':'AI 协作','document':'共享全文','selection':'共享选段'}[self.mode]
        self.desk.agent.setText(title)
        self.desk.agent.setToolTip('管理本机 MCP 协作' if self.mode=='off' else title+' · '+self.client)

    def reset(self,outcome='disconnected'):
        if self.owner:self.last_owner,self.last=self.owner,outcome
        self.owner=self.client=''
        self.mode='off'
        self.selection=self.pending=None
        self.revision=str(uuid.uuid4())
        self.build='idle'
        self.refresh()

    def expire(self):
        if self.mode!='off' and time.monotonic()>=self.until:
            self.reset('expired')
            self.desk.say('AI 协作已到期')

    def changed(self):
        self.revision=str(uuid.uuid4())
        self.build='idle'
        if self.applying:return
        if self.mode=='selection':
            self.reset('stale')
            self.desk.say('文稿有改动，已停止共享选段')
        elif self.pending:
            self.pending=None
            self.last='stale'
            self.refresh()
            self.desk.say('旧建议已失效，请让 Agent 重新读取')

    def allow(self,selection):
        self.expire()
        if self.mode!='pending' or not self.desk.path or self.desk.editor.composing:return False
        c=self.desk.editor.textCursor()
        if selection and not c.hasSelection():return False
        self.selection=(c.selectionStart(),c.selectionEnd()) if selection else None
        self.mode='selection' if selection else 'document'
        self.build='idle'
        self.revision=str(uuid.uuid4())
        self.until=time.monotonic()+900
        self.last='none'
        self.refresh()
        self.desk.say('已授权 '+self.client+'，点击底栏可随时停止')
        return True

    def current(self):
        data=dict(state=self.mode,pairing_code=self.owner[:8].upper(),review='pending' if self.pending else self.last,
                  expires_in=max(0,int(self.until-time.monotonic())))
        if self.mode=='pending':
            data['hint']='请在晴雨二号底栏点「连接请求」，核对配对码，选择共享范围。'
        else:
            data['revision']=self.revision
            if self.mode=='document':data['compile']='running' if self.desk.job else self.build
        return data

    def text(self):
        body=self.desk.editor.toPlainText()
        if self.selection is None:return body
        start,end=self.selection
        return body.encode('utf-16-le')[2*start:2*end].decode('utf-16-le')

    def receive(self,packet):
        self.expire()
        session=packet.get('session')
        name,args=packet.get('name'),packet.get('args')
        if not isinstance(session,str) or str(uuid.UUID(session))!=session.lower() or not valid(name,args):
            return {'error':'invalid_request'}
        if name=='qingyu_disconnect':
            if session==self.owner:self.reset()
            return dict(state='off')
        if name=='qingyu_connect' and self.mode=='off':
            if not self.desk.path:return {'error':'no_document'}
            raw=str(packet.get('client','MCP'))[:36]
            self.client=''.join(c for c in raw if c.isalnum() or c in ' ._-') or 'MCP'
            self.owner=session
            self.mode='pending'
            self.until=time.monotonic()+180
            self.last='none'
            self.refresh()
            self.desk.say('Agent 请求连接 · 核对 '+session[:8].upper()+' 后点「连接请求」')
        if session!=self.owner:
            if name=='qingyu_status':return dict(state='off',review=self.last if self.last_owner==session else 'none')
            return {'error':'busy' if name=='qingyu_connect' else 'not_authorized'}
        if name in ('qingyu_status','qingyu_connect'):return self.current()
        if self.mode=='pending':return {'error':'awaiting_consent'}
        if self.desk.editor.composing:return {'error':'editor_busy'}
        if args.get('revision',self.revision)!=self.revision:return {'error':'stale_revision'}
        if name=='qingyu_read':
            start=args.get('offset',0)
            if start and 'revision' not in args:return {'error':'revision_required'}
            text=self.text()
            if start>len(text):return {'error':'invalid_offset'}
            end=start+args.get('limit',6000)
            out=dict(self.current(),text=text[start:end],offset=start)
            if end<len(text):out['next_offset']=end
            return out
        if self.pending:return {'error':'review_pending'}
        if name=='qingyu_propose':
            before,after=args['original'],args['replacement']
            if before==after or '\r' in after:return {'error':'invalid_edit'}
            text=self.text()
            loc=text.find(before)
            if loc==-1 or (not before and text):return {'error':'original_not_found'}
            if text.find(before,loc+1)!=-1:return {'error':'ambiguous_original'}
            start=units(text[:loc])+(self.selection[0] if self.selection else 0)
            self.pending=dict(args,start=start)
        elif name=='qingyu_request_compile':
            if self.mode!='document':return {'error':'full_document_required'}
            self.pending=dict(args,explanation='请求保存并编译当前文稿')
        else:return {'error':'unknown_tool'}
        self.refresh()
        self.desk.say('收到 '+self.client+' 的建议，点击「待审建议」')
        return self.current()

    def reject(self):
        self.pending=None
        self.last='rejected'
        self.refresh()
        self.desk.say('已拒绝，源码保持原样')

    def apply(self,compile_now=False):
        self.expire()
        change=self.pending
        d=self.desk
        if not change or change['revision']!=self.revision or d.job or d.editor.composing or not d.disk_current():return False
        if 'start' in change:
            c=d.editor.textCursor()
            c.setPosition(change['start'])
            c.setPosition(change['start']+units(change['original']),QTextCursor.KeepAnchor)
            if c.selectedText().replace('\u2029','\n')!=change['original']:return False
            self.applying=True
            try:
                c.beginEditBlock()
                c.insertText(change['replacement'])
                c.endEditBlock()
                d.editor.setTextCursor(c)
            finally:self.applying=False
            self.revision=str(uuid.uuid4())
            d.say('已采纳建议，可按 Ctrl+Z 撤销')
        self.last='accepted'
        self.pending=None
        if self.mode=='selection':self.reset('accepted')
        else:self.refresh()
        if compile_now or 'start' not in change:d.compile()
        return True

    def copy_config(self,index):
        exe=str(BASE/'python.exe')
        script=str(BASE/'app/mcp_bridge.py')
        def quote(s):return "'"+s.replace("'","''")+"'"
        cmd=quote(exe)+' -I -B '+quote(script)
        data={'mcpServers':{'qingyu':{'command':exe,'args':['-I','-B',script]}}}
        value=['codex mcp add qingyu -- '+cmd,
               'claude mcp add --transport stdio --scope user qingyu -- '+cmd,
               json.dumps(data,ensure_ascii=False,indent=2)][index]
        QApplication.clipboard().setText(value)
        self.desk.say('已复制连接配置')

    def panel(self):
        self.expire()
        d=QDialog(self.desk)
        d.setWindowTitle('晴雨二号 · AI 协作')
        d.setMinimumWidth(540)
        layout=QVBoxLayout(d)
        layout.setContentsMargins(20,20,20,20)
        layout.setSpacing(12)
        actions=QHBoxLayout()
        def line(s):
            label=QLabel()
            label.setTextFormat(Qt.PlainText)
            label.setWordWrap(True)
            label.setText(s)
            layout.addWidget(label)
        def action(title,code,enabled=True,main=False):
            button=QPushButton(title)
            button.setEnabled(enabled)
            button.setAutoDefault(False)
            if main:button.setObjectName('main')
            button.clicked.connect(lambda *_:d.done(code))
            actions.addWidget(button)
        mode=self.mode
        pending=self.pending
        session=self.owner
        if not self.server.isListening():
            line('本机服务不可用，请检查是否已打开另一个晴雨二号。')
            action('关闭',0)
        elif mode=='off':
            line('在 PowerShell 中运行复制的命令，重启客户端，然后说「调用 qingyu_connect，等我确认」。')
            line('共享默认关闭。核对配对码并选择共享范围后，客户端才能读取文字。')
            for i,title in enumerate(['复制 Codex 命令','复制 Claude Code 命令','复制 MCP JSON']):
                action(title,i+10)
            action('关闭',0)
        elif mode=='pending':
            line('核对配对码   '+session[:8].upper()+'     ·     客户端自报名称   '+self.client)
            line('共享范围包括未保存的文字。客户端可能将内容发送到外部模型。未公开文稿请谨慎授权。')
            line('授权最多 15 分钟，切换文稿即断开。选段共享在修改后结束。')
            action('拒绝',1)
            action('仅共享选段',2,self.desk.editor.textCursor().hasSelection(),True)
            action('共享整篇',3)
        elif pending:
            line('审阅请求 · '+self.client)
            line(pending['explanation'])
            if 'original' in pending:
                for name,key in [('原文','original'),('建议替换为','replacement')]:
                    line(name)
                    view=QPlainTextEdit()
                    view.setReadOnly(True)
                    view.setPlainText(pending[key])
                    layout.addWidget(view)
                line('请核对 LaTeX 命令，采纳后遵循当前的自动编译设置。')
            action('稍后',0)
            action('拒绝',4)
            if 'original' in pending:action('采纳',5,main=True)
            action('采纳并编译' if 'original' in pending else '保存并编译',6)
        else:
            line(('正在共享选段' if mode=='selection' else '正在共享整篇')+' · '+self.client+' · '+session[:8].upper())
            line('建议需要你确认后才能应用。剩余约 '+str(max(1,int((self.until-time.monotonic())/60+1)))+' 分钟。')
            action('继续协作',0)
            action('停止共享',1)
        layout.addLayout(actions)
        answer=d.exec()
        if answer>=10:self.copy_config(answer-10);return
        if self.owner!=session or self.pending is not pending:return
        if answer==1:self.reset('denied' if mode=='pending' else 'disconnected')
        if answer in (2,3) and not self.allow(answer==2):self.desk.say('请重新选择或发起连接')
        if answer==4:self.reject()
        if answer in (5,6) and not self.apply(answer==6):
            self.desk.say('建议已过期、外部文件发生变化或编辑器正忙，请核对后重试。',True)
