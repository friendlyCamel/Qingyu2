"""Isolated IPC & editing checks, only used with --self-test."""
import sys,json
from PySide6.QtCore import QProcess
from time import monotonic,sleep
from uuid import uuid4
from PySide6.QtGui import QTextCursor
from mcp_bridge import BASE,pack
from collaboration import units

def verify(ui,app):
    assert ui.test and ui.path.is_relative_to(ui.test)
    host=ui.collaboration
    name='Qingyu-test-'+str(uuid4())
    assert host.start(name)
    def client():
        child=QProcess(ui)
        exe=BASE/'python.exe' if sys.platform=='win32' else sys.executable
        code=('import sys; sys.path[:0]='+repr(sys.path)+'; from mcp_bridge import Bridge,QCoreApplication; '
              'app=QCoreApplication([]); Bridge('+repr(name)+').run()')
        child.start(str(exe),['-I','-B','-c',code])
        assert child.waitForStarted()
        child.write(pack(dict(jsonrpc='2.0',id=1,method='initialize',params=dict(protocolVersion='2025-06-18'))))
        child.write(pack(dict(jsonrpc='2.0',method='notifications/initialized')))
        assert child.waitForReadyRead(10000),bytes(child.readAllStandardError())
        assert json.loads(bytes(child.readLine()))['result']['serverInfo']['name']=='qingyu'
        return child
    first,second=client(),client()
    def call(tool,args=None,bridge=first):
        bridge.write(pack(dict(jsonrpc='2.0',id=2,method='tools/call',params=dict(name='qingyu_'+tool,arguments=args or {}))))
        until=monotonic()+7
        while not bridge.canReadLine() and monotonic()<until:
            app.processEvents()
            sleep(.005)
        assert bridge.canReadLine(),(tool,bytes(bridge.readAllStandardError()))
        return json.loads(json.loads(bytes(bridge.readLine()))['result']['content'][0]['text'])
    editor=ui.editor
    sample=ui.path
    saved=sample.read_bytes()
    text='甲🌦乙\n'+r'\section{光}'+'\n第二行\n末尾'
    passage=r'\section{光}'+'\n第二行'
    editor.setPlainText(text)
    initial=call('read')
    assert initial.get('error')=='not_authorized',initial
    assert call('connect')['state']=='pending'
    assert call('read').get('error')=='awaiting_consent'
    assert call('connect',bridge=second).get('error')=='busy'
    assert not host.allow(True)
    c=editor.textCursor()
    start=units(text[:text.index(passage)])
    c.setPosition(start)
    c.setPosition(start+units(passage),QTextCursor.KeepAnchor)
    editor.setTextCursor(c)
    assert host.allow(True)
    c.clearSelection()
    editor.setTextCursor(c)
    result=call('read')
    assert result['text']==passage
    assert call('read',bridge=second).get('error')=='not_authorized'
    rev=result['revision']
    assert call('request_compile',dict(revision=rev)).get('error')=='full_document_required'
    edit=dict(revision=rev,original=passage,replacement=r'\section{波}',explanation='测试')
    assert call('propose',edit)['review']=='pending' and editor.toPlainText()==text
    host.reject()
    assert editor.toPlainText()==text and call('status')['review']=='rejected'
    assert call('propose',edit)['review']=='pending' and host.apply()
    assert editor.toPlainText()==text.replace(passage,edit['replacement'])
    assert call('status')['state']=='off'
    editor.undo()
    assert editor.toPlainText()==text
    assert call('connect')['state']=='pending' and host.allow(False)
    page=call('read',dict(limit=2))
    assert page['text']=='甲🌦' and page['next_offset']==2
    rev=edit['revision']=page['revision']
    assert call('read',dict(offset=2,revision=rev))['text']==text[2:]
    assert call('propose',dict(edit,original='\n')).get('error')=='ambiguous_original'
    assert call('propose',edit)['review']=='pending'
    editor.insertPlainText('改')
    assert not host.apply() and call('propose',edit).get('error')=='stale_revision'
    assert call('request_compile',dict(revision=call('status')['revision']))['review']=='pending'
    host.reject()
    host.until=monotonic()-1
    assert call('read').get('error')=='not_authorized'
    assert call('connect')['state']=='pending' and host.allow(False)
    assert ui.load(sample) and call('status')['state']=='off'
    assert sample.read_bytes()==saved
    host.stop()
    for child in (first,second):
        child.closeWriteChannel()
        assert child.waitForFinished(6000) and child.exitCode()==0
