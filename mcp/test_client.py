"""Run with a stdio command as argv. Does not request document access."""
import json, subprocess, sys
from pathlib import Path

def request(i,method,**params):
    message=dict(jsonrpc='2.0',method=method,params=params)
    if i is not None:message['id']=i
    return json.dumps(message,ensure_ascii=False)+'\n'

data=request(1,'tools/list')+request(2,'initialize',protocolVersion='2025-06-18',capabilities={},
    clientInfo=dict(name='Qingyu-check',version='1'))
data+=request(None,'notifications/initialized')+request(3,'ping')+request(4,'tools/list')
data+=request(5,'tools/call',name='qingyu_read',arguments=dict(limit=True))
data+=request(6,'tools/call',name='qingyu_read',arguments=dict(path='禁止'))
data+=request(7,'tools/call',name='qingyu_status',arguments={})
data+=request(8,'tools/call',name='qingyu_read',arguments={})
data+=request(9,'tools/call',name='qingyu_propose',arguments={})
process=subprocess.run(sys.argv[1:],input=data.encode(),stdout=subprocess.PIPE,timeout=45,check=True)
replies=[json.loads(s) for s in process.stdout.splitlines()]
assert [r['id'] for r in replies]==list(range(1,10))
r=[None]+replies
assert r[1]['error']['code']==-32002
assert r[2]['result']['protocolVersion']=='2025-06-18' and r[3]['result']=={}
assert r[4]['result']['tools']==json.loads(Path(__file__).with_name('tools.json').read_text(encoding='utf8'))
for i in (5,6,9):assert r[i]['error']['code']==-32602
for i in (7,8):
    result=json.loads(r[i]['result']['content'][0]['text'])
    assert 'text' not in result
    assert result.get('error') in ('editor_unavailable','not_authorized') or (i==7 and result.get('state')=='off')
print('MCP handshake, six schemas, argument validation and default privacy OK')
