"""Qingyu stdio MCP transport. No filesystem tools and no network listener."""
import json, os, sys, uuid, time
from pathlib import Path

BASE = Path(__file__).resolve().parents[1]
if sys.platform == 'win32':
    dll_handles = [os.add_dll_directory(str(BASE / n)) for n in ('.','PySide6','shiboken6')]
from PySide6.QtCore import QCoreApplication
from PySide6.QtNetwork import QLocalSocket

TOOLS = json.loads((BASE / 'tools.json' if (BASE/'tools.json').exists()
                    else BASE.parent / 'mcp/tools.json').read_text(encoding='utf8'))
SCHEMAS = {t['name']: t['inputSchema'] for t in TOOLS}
VERSIONS = ['2025-11-25','2025-06-18','2025-03-26','2024-11-05']
MAX_PACKET = 512*1024
# QLocalServer uses Windows named pipes with UserAccessOption.
ENDPOINT = 'friendlyCamel-Qingyu2-v1'

def valid(name,args):
    if not isinstance(name,str) or name not in SCHEMAS or not isinstance(args,dict):return False
    schema=SCHEMAS[name]
    if set(schema.get('required',[]))-args.keys():return False
    for k,v in args.items():
        spec=schema['properties'].get(k)
        if not spec:return False
        if spec['type']=='integer':
            if type(v)!=int or not spec['minimum']<=v<=spec['maximum']:return False
        elif not isinstance(v,str) or '\0' in v or not spec.get('minLength',0)<=len(v)<=spec['maxLength']:
            return False
        elif any(0xd800<=ord(c)<=0xdfff for c in v):return False
    return True

def pack(v):
    return json.dumps(v,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode('utf-8')+b'\n'

class Bridge:
    def __init__(self,endpoint=ENDPOINT):
        self.session=str(uuid.uuid4())
        self.client='MCP'
        self.endpoint=endpoint
        self.state=0
        self.contacted=False

    def relay(self,name,args):
        payload=pack(dict(session=self.session,client=self.client,name=name,args=args))
        sock=QLocalSocket()
        try:
            sock.connectToServer(self.endpoint)
            if not sock.waitForConnected(1000):return {'error':'editor_unavailable','hint':'请先打开晴雨二号，再重试连接。'}
            if sock.write(payload)!=len(payload):return {'error':'write_failed'}
            sock.flush()
            end=time.monotonic()+4
            while not sock.canReadLine():
                left=int(1000*(end-time.monotonic()))
                if left<=0 or sock.bytesAvailable()>MAX_PACKET:return {'error':'timeout'}
                if not sock.waitForReadyRead(left) and not sock.canReadLine():return {'error':'no_reply'}
            return json.loads(bytes(sock.readLine(MAX_PACKET)))
        finally:sock.abort()

    def handle(self,q):
        def error(code,msg,identifier=None):
            return {'jsonrpc':'2.0','id':identifier,'error':{'code':code,'message':msg}}
        if not isinstance(q,dict) or q.get('jsonrpc')!='2.0':return error(-32600,'Invalid request')
        m=q.get('method')
        if not m and ('result' in q or 'error' in q):return
        if not isinstance(m,str):return error(-32600,'Invalid request')
        if 'id' not in q:
            if m=='notifications/initialized' and self.state==1:self.state=2
            return
        identifier=q['id']
        if type(identifier) not in [str,int]:return error(-32600,'Invalid id')
        p=q.get('params',{})
        if not isinstance(p,dict):return error(-32602,'Invalid params',identifier)
        if m=='ping':value={}
        elif m=='initialize':
            version=p.get('protocolVersion')
            if self.state or not isinstance(version,str):return error(-32602,'Invalid initialization',identifier)
            info=p.get('clientInfo')
            if isinstance(info,dict) and isinstance(info.get('name'),str):self.client=info['name'][:36]
            value=dict(protocolVersion=version if version in VERSIONS else VERSIONS[0],
                       capabilities={'tools':{'listChanged':False}},serverInfo={'name':'qingyu','version':'1.3.0'},
                       instructions='Call qingyu_connect for permission. Only read approved text. Proposals require review in Qingyu. Do not bypass it with filesystem tools.')
            self.state=1
        elif self.state!=2:return error(-32002,'Not initialized',identifier)
        elif m=='tools/list':value={'tools':TOOLS}
        elif m=='tools/call':
            name=p.get('name')
            args=p.get('arguments',{})
            if not valid(name,args):return error(-32602,'Invalid tool or arguments',identifier)
            if name=='qingyu_connect':self.contacted=True
            reply=self.relay(name,args)
            value=dict(content=[dict(type='text',text=pack(reply).decode('utf8').strip())],isError='error' in reply)
        else:return error(-32601,'Method not found',identifier)
        return dict(jsonrpc='2.0',id=identifier,result=value)

    def run(self):
        try:
            while True:
                data=sys.stdin.buffer.readline(MAX_PACKET+1)
                if not data or len(data)>MAX_PACKET:break
                if not data.strip():continue
                try:
                    request=json.loads(data)
                    pack(request)
                    reply=self.handle(request)
                except (ValueError,UnicodeError,RecursionError):
                    reply={'jsonrpc':'2.0','id':None,'error':{'code':-32700,'message':'Parse error'}}
                if reply is not None:
                    sys.stdout.buffer.write(pack(reply))
                    sys.stdout.buffer.flush()
        finally:
            if self.contacted:self.relay('qingyu_disconnect',{})

if __name__=='__main__':
    app=QCoreApplication(['Qingyu MCP'])
    Bridge().run()
