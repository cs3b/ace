import assert from 'node:assert/strict'
import {once} from 'node:events'
import net from 'node:net'
import {createInterface} from 'node:readline'
import install from '../../../libexec/manager-tools.mjs'
import {operation,wakeCommand} from '../../../libexec/manager.mjs'

const target = 'pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
const prefix = ['--actor','self','--target',target,'--json']
const relay = (...args) => wakeCommand([...prefix,...args],'self','eyes.json',target)
for (const ref of ['ace-t.vj3#2','executor:ace-t.vj3#12','github#1','pr-activity:github#370#2']) {
  assert.deepEqual(relay('eyes','status',ref),{argv:[...prefix,'eyes','status',ref],effect:false})
  assert.throws(()=>relay('eyes','ack',ref))
  assert.throws(()=>relay('--present','eyes','ack',ref))
  for (const action of ['confirm','reject']) assert.throws(()=>relay('delivery',action,ref))
}
for (const ref of ['#2','x#','x#02','x#0','x#2#1','x#2#2#2','x#2 --present','x#2/','x#2\n','x'.repeat(255)+'#2']) {
  for (const action of ['status','ack']) assert.throws(()=>relay('eyes',action,ref))
}

let tool
install({on(){}, registerTool(t){tool=t}})
const ask = async args => (await tool.execute('',args)).content[0].text
const id = 'abc.t.321', revision = 'a'.repeat(64), text = 'private text'
const lookup = {action:'intake',id}
const delegate = {action:'delegate',id,revision}
const question = {action:'question',text}
const requests = []
let connections = 0, response = ''
const server = net.createServer(socket=>{
  connections++
  createInterface({input:socket}).once('line',line=>{
    const args = JSON.parse(line)
    operation(args)
    requests.push(args)
    socket.end(response)
  })
})
server.listen(process.argv[2])
await once(server,'listening')
const connect = net.connect
net.connect = path=>{
  assert.equal(path,'/run/manager')
  return connect(process.argv[2])
}
try {
  assert.match(tool.description,/overseer-task.*intake.*id/)
  assert.match(tool.description,/report wake.*intake.*HITL id.*read_request.*before judgment/)
  for (const bad of [
    {...lookup,id:id+'#2'}, ...['read','delegate','handoff'].map(action=>({action,id:id+'#2',revision})),
    {...delegate,text}, {...question,id}, {...delegate,page:0}, {...lookup,page:0},
    {...lookup,page:undefined}, {...lookup,revision}, {...lookup,id:'bad id'},
    {action:'intake',page:'1'}, {action:'intake',page:1000}, {action:'intake',page:-1},
    {action:'read',id}, {...delegate,revision:'bad'}, {...delegate,action:'handoff',text},
    {...question,text:12}, {...question,text:'  '}, {...question,text:'x\ny'}, {...question,text:'ą'.repeat(1001)},
    {action:'report',text,revision}, {action:'delegate',watch:[]}, {action:'write'}
  ]) {
    assert.throws(()=>operation(bad))
    const result = await ask(bad)
    assert.match(result,/refused.*not sent/i)
    assert.throws(()=>tool.prepareArguments(bad),{message:result})
    assert(!result.includes(text))
    if (bad.action==='delegate') assert.match(result,/delegate.*id.*revision.*omit text/i)
    if (bad.action==='question') assert.match(result,/question.*text.*omit id/i)
  }
  assert.equal(connections,0)
  assert.match(await ask({action:'read',id,revision}),/overseer-task.*intake.*id/)
  assert.match(await ask({...delegate,revision:'b'.repeat(64)}),/unconfirmed/)
  assert.match(await ask(question),/unconfirmed.*do not retry/i)
  assert.equal(connections,3)
  assert.deepEqual(requests,[{action:'read',id,revision},{...delegate,revision:'b'.repeat(64)},question])

  const intake = {tasks:[{id,revision,eligible:true,actions:['delegate']}],events:[],more:false}
  const dispatch = {task:'abc.t.123',manager:id,assignment:'one',status:'running'}
  const delivery = {id:'test',delivered:true}
  const report = {action:'report',text:'ą'.repeat(1000)}
  response = JSON.stringify(intake)+'\n'
  assert.equal(tool.prepareArguments(lookup),lookup)
  const [row] = JSON.parse(await ask(lookup)).tasks
  response = JSON.stringify(dispatch)+'\n'
  assert.equal(await ask(tool.prepareArguments({action:'delegate',id:row.id,revision:row.revision})),response)
  assert.deepEqual(requests.slice(3),[lookup,delegate])
  for (const [valid,result] of [[{action:'intake'},intake], [{action:'intake',page:999},intake],
    [{...delegate,action:'handoff'},dispatch], [report,delivery], [question,{...delivery,delivered:false}]]) {
    response = JSON.stringify(result)+'\n'
    assert.equal(tool.prepareArguments(valid),valid)
    assert.equal(await ask(valid),response)
    assert.deepEqual(requests.at(-1),valid)
  }
  assert.equal(connections,10)
  const invalid = [
    [delegate,'{"assignment":"job","status":"runn'], [report,'{"id":"test","delivered":tru'],
    [delegate,JSON.stringify(dispatch)], [report,'{"delivered":}\n'], [delegate,'null\n'],
    [delegate,'[]\n'], [report,'true\n'], [report,'{}\n'], [delegate,'{"ok":1}\n{"ok":2}\n'],
    [report,Buffer.concat([Buffer.from('{"id":"'),Buffer.from([0xff]),Buffer.from('"}\n')])]
  ]
  for (const [args,fragment] of invalid) {
    response = fragment
    const result = await ask(args)
    assert.match(result,args === report ? /Delivery unconfirmed.*Do not retry/ : /Operation unconfirmed/)
    assert.doesNotMatch(result,/not sent|assignment|delivered/)
  }
  assert.equal(connections,10+invalid.length)
  assert.deepEqual(requests.slice(10),invalid.map(([args])=>args))
} finally {
  net.connect = connect
  server.close()
}
