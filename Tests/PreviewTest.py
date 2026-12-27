"""Offline UFI and APNs payload fixtures. Never access a real inbox or Apple."""
import base64, json, os, subprocess, tempfile
from pathlib import Path

src = Path("App/Monitor.txt").read_text()
js = Path("Relay/relay.cjs").read_text()
js = js[js.index("function payload"):js.index("function notify")]
js += """const assert=require('assert')
const opt=JSON.parse(require('fs').readFileSync(0,'utf8'))
const x=payload(false,opt.preview)
assert.equal(x.aps.alert.title,'F50 · 10000')
assert.equal(x.aps.alert.body,'测试短信 🍀')
assert.equal(x.messageID,'12-sample')
assert.equal(payload(false).aps.alert.body,'F50 Pro 收到新短信')
assert.equal(payload(true,opt.preview).aps.alert.body,'推送已连通')
assert(!payload('boot',opt.preview).messageID)
assert.equal(Array.from(payload(false,{body:'🛜'.repeat(300)}).aps.alert.body).length,140)
"""
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    (root/'jq').symlink_to('/usr/bin/jq')
    (root/'ufi_req').write_text('#!/bin/sh\ncat fixture\n')
    (root/'ufi_req').chmod(0o700)
    (root/'event.json').write_text('{"key":"example"}')
    script = src[src.index('preview_event()'):src.index('boot=$(cat')]
    script += '\nbase=$PWD\nsend(){ case "$*" in *"@-"*) cat;; *) cat event.json;; esac; }\nsend_event\n'
    def event(rows,on=True):
        (root/'fixture').write_text(json.dumps({'messages':rows}))
        (root/'preview').write_text('1' if on else '0')
        return json.loads(subprocess.check_output(['sh','-c',script],cwd=root,timeout=3))
    msg={'tag':'1','id':12,'number':'00310030003000300030','date':'sample',
         'content':base64.b64encode('测试短信 🍀'.encode()).decode()}
    sample=event([dict(msg,tag='0'),msg])
    assert 'preview' in sample
    subprocess.run(['node','-e',js],input=json.dumps(sample).encode(),check=True)
    assert event([msg],False)==event([])==event([dict(msg,tag='0')])=={'key':'example'}
    assert event(json.dumps([dict(msg,content='6D4B8BD577ED4FE1')]))['preview']['body']=='测试短信'
    assert event([dict(msg,content='长'*300)])['preview']['body']=='长'*140
print('PASS · 开关、只读未读、中文、表情、截断、定位、通用提示及测试隔离')
