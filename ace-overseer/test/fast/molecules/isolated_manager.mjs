import fs from 'node:fs'
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import install from '/run/manager-tools.mjs'

const root = process.cwd()
const host = root.slice(0,root.lastIndexOf('/'))
for (const path of ['/bin/sh','/usr/bin/bash','/usr/bin/git','/run/herdr',host+'/auth.json',
  host+'/role.json',root+'/.git',root+'/.ace-local/hitl',root+'/.ace-wt',
  '/proc/1/root'+host+'/auth.json',process.env.PI_CODING_AGENT_DIR+'/launch.json']) {
  assert.equal(fs.existsSync(path),false,path)
}
assert(!JSON.stringify(process.env).includes('synthetic-'))
assert.equal(process.argv.filter(v=>v==='--session').length,1)
assert(process.argv[process.argv.indexOf('--session')+1].startsWith(process.env.PI_CODING_AGENT_DIR+'/sessions/'))
assert(!process.argv.includes(host+'/auth.json'))
assert(process.argv.includes('ace_eyes,ace_manage'))
assert.equal(process.env.ACE_EYES_REPORTS_ONLY,'1')
assert(process.argv.includes('zai/glm-5.4'))
const tools={},handlers={}
install({on:(name,fn)=>handlers[name]=fn,registerTool:tool=>tools[tool.name]=tool,
  setActiveTools:list=>assert.deepEqual(list,['ace_eyes','ace_manage'])})
handlers.session_start()
for(const toolName of ['read','write','bash','edit','herdr','merge']) assert(handlers.tool_call({toolName}).block)
assert((await tools.ace_manage.execute('',{watch:[]})).content[0].text.includes('refused'))
const prefix=['--actor','overseer','--target','pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','--json']
const run=(...args)=>JSON.parse(execFileSync('/run/watch-proxy',[...prefix,...args],{stdio:['ignore','pipe','ignore']}))
run('state','import')
assert(process.env.ACE_OVERSEER_FIRST_PROMPT.startsWith('Begin your first turn now.'))
const binding = run('delivery','busy','--pid','123456789').binding
assert(binding.pid > 1 && binding.pid !== 123456789)
run('delivery','settle-busy','a'.repeat(64))
assert.equal(run('delivery','receipt','a'.repeat(64)).text,'settled')
assert.equal(run('delivery','receipt','b'.repeat(64)).text,'unknown')
for (const receipts of [['bad'], ['--config','/etc/passwd'], Array(33).fill('b'.repeat(64))]) {
  assert.throws(()=>run('delivery','settle',...receipts))
  assert.throws(()=>run('delivery','receipt',...receipts))
}
for(const args of [['--present','eyes','process-reports'],['--present','eyes','ack','task'],
  ['eyes','start','--config','/etc/passwd'],['watch','add','test','--path','/'],['delivery','busy','--pid','bad']]) {
  assert.throws(()=>run(...args))
}
const res = await fetch('http://127.0.0.1:19081/api/v1/user')
assert.equal(res.status,403)
console.log(JSON.stringify(binding))
