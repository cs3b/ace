import {route,relay} from '../../../libexec/routes.mjs'
import assert from 'node:assert/strict'
import {PassThrough} from 'node:stream'
import {EventEmitter, once} from 'node:events'

const worker = {expires_at:Math.floor(Date.now()/1000)+60, role:'worker', origin:'https://forge.invalid', provider:'https://model.invalid',
  account:'builder', repo:'owner/project', fork:'builder/project', branch:'candidate',base:'main'}
const verifier = {...worker, role:'verifier', number:8, head:'1'.repeat(40)}
const integrator = {...verifier, role:'integrator', method:'squash'}
const api = '/api/v1/repos/owner/project/pulls'
const merge = api + '/8/merge'
const approved = {Do:'squash',head_commit_id:integrator.head}
const post = (who,where,data) => route(who,'POST',where,JSON.stringify(data))
for (const who of [worker,verifier,integrator]) {
  assert.equal(route(who,'GET','/api/v1/user'),undefined)
  assert.equal(route(who,'GET',api+'/8').kind,'forge')
  for (const uri of ['?limit=50&page=1&state=open','/8/reviews?limit=50&page=2','/8/files?limit=50&page=1']) {
    assert.equal(route(who,'GET',api+uri).kind,'forge')
  }
  for (const uri of ['?limit=50&page=1&page=2','?limit=50&page=1&state=closed','/8/reviews?limit=50&page=1&state=open']) {
    assert.equal(route(who,'GET',api+uri),undefined)
  }
  assert.equal(Boolean(route(who,'GET','/api/v1/repos/owner/project/forks?limit=50&page=1')),who===worker)
  assert.equal(route(who,'GET','/owner/project.git/info/refs?service=git-upload-pack').kind,'git')
  assert.equal(post(who,'/v4/chat/completions',{model:'glm-5.4',stream:true}).kind,'model')
  assert.equal(post(who,'/v4/chat/completions',{model:'other'}),undefined)
  assert.equal(route(who,'POST','/owner/project.git/git-receive-pack','{}'),undefined)
  assert.equal(Boolean(route(who,'POST','/builder/project.git/git-receive-pack','{}')),who===worker)
  assert.equal(Boolean(post(who,api,{head:'builder:candidate',base:'main',title:'work'})),who===worker)
  for (const title of ['WIP: draft',' [wip] draft','']) {
    assert.equal(post(who,api,{head:'builder:candidate',base:'main',title}),undefined)
  }
  assert.equal(route(who,'PATCH',api+'/8',JSON.stringify({title:'ready'})),undefined)
  assert.equal(Boolean(post(who,api+'/8/reviews',{commit_id:verifier.head,event:'APPROVED'})),who===verifier)
  assert.equal(Boolean(post(who,merge,approved)),who===integrator)
  assert.equal(post(who,merge,{...approved,head_commit_id:'2'.repeat(40)}),undefined)
  assert.equal(post(who,merge,{...approved,force:true}),undefined)
  assert.equal(route(who,'GET',api+'/8/../../tokens'),undefined)
  assert.equal(route(who,'GET','https://other.invalid' + api),undefined)
}
const keys = {model:'synthetic-model-key',forge:'synthetic-forge-key'}
async function exchange(statusCode, parts, type = 'text/event-stream') {
  const request = new PassThrough()
  request.method='POST'
  request.url='/v4/chat/completions'
  request.headers={authorization:'malicious',host:'other.invalid'}
  const response = new PassThrough()
  response.writeHead = status => { response.status = status }
  const done = once(response,'finish')
  relay(worker,keys,request,response,(url,opts,reply) => {
    assert.equal(url,'https://model.invalid/v4/chat/completions')
    assert.equal(opts.headers.Authorization,'Bearer '+keys.model)
    assert.equal(opts.headers.host,undefined)
    const upstream = new EventEmitter()
    upstream.setTimeout = () => {}
    upstream.end = () => {
      const result = new PassThrough()
      result.statusCode = statusCode
      result.headers = {'content-type':type,location:'https://other.invalid/'}
      reply(result)
      parts.forEach(part => result.write(part))
      result.end()
    }
    return upstream
  })
  request.end(JSON.stringify({model:'glm-5.4',stream:true}))
  await done
  return [response.status, response.read()?.toString()]
}
const frame = text => 'data: '+JSON.stringify({choices:[{delta:{content:text}}]})+'\n\n'
const done = 'data: [DONE]\n\n'
const good = frame('safe')+done
assert.deepEqual(await exchange(200,[good]),[200,good])
assert.deepEqual(await exchange(200,[frame('synthetic-'),frame('model-key'),done]),[403,undefined])
assert.deepEqual(await exchange(200,[frame(keys.forge),done]),[403,undefined])
assert.deepEqual(await exchange(200,[frame(keys.forge).replace('synthetic','\\u0073ynthetic'),done]),[403,undefined])
assert.deepEqual(await exchange(302,['redirect']),[403,undefined])
assert.deepEqual(await exchange(409,[keys.forge]),[409,undefined])
for (const value of ['not framed',frame('truncated'),done,'data: broken\n\n'+done,'{"value":"safe"}']) {
  assert.deepEqual(await exchange(200,[value]),[403,undefined])
}
for (const stream of [false,null,undefined]) {
  assert.equal(post(worker,'/v4/chat/completions',{model:'glm-5.4',stream}),undefined)
}
for (const text of ['safe',keys.model]) {
  const ordinary = JSON.stringify({value:text}).replace('synthetic','\\u0073ynthetic')
  assert.deepEqual(await exchange(200,[ordinary],'application/json'),[403,undefined])
}

// The client can finish a previously opened request after cancellation.
import fs from 'node:fs'
import os from 'node:os'
import {createHash} from 'node:crypto'
import {workerRelay} from '../../../libexec/worker-relay.mjs'
const dir = fs.mkdtempSync(os.tmpdir()+'/lease-upload-')
try {
  const credential = dir+'/credential'
  const policy = {...worker, commission:'worker',lease:'lease-1',credential,state:'active'}
  const config = {policy:dir+'/worker.json',digest:createHash('sha256').update(JSON.stringify(policy)).digest('hex')}
  for (const change of ['none','slot','credential']) {
    fs.rmSync(credential,{force:true})
    fs.writeFileSync(credential,keys.forge,{mode:0o400})
    fs.writeFileSync(config.policy,JSON.stringify(policy),{mode:0o600})
    let calls = 0
    const handle = workerRelay(config,policy,keys,()=>{calls++; throw Error('offline')})
    const request = Object.assign(new EventEmitter(), {method:'POST',url:api})
    const response = {writeHead(status){this.status=status},end(){}}
    handle(request,response)
    request.emit('data',Buffer.from(JSON.stringify({head:'builder:candidate',base:'main',title:'work'})))
    if (change==='slot') fs.writeFileSync(config.policy,JSON.stringify({...policy,state:'revoking'}))
    if (change==='credential') fs.unlinkSync(credential)
    request.emit('end')
    assert.equal(calls,change==='none' ? 1 : 0)
    assert.equal(response.status,403)
  }
} finally { fs.rmSync(dir,{recursive:true}) }
