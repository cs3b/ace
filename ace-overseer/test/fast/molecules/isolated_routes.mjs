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
  assert.equal(route(who,'GET',api+'/8').kind,'forge')
  assert.equal(route(who,'GET','/owner/project.git/info/refs?service=git-upload-pack').kind,'git')
  assert.equal(post(who,'/v4/chat/completions',{model:'glm-5.4'}).kind,'model')
  assert.equal(post(who,'/v4/chat/completions',{model:'other'}),undefined)
  assert.equal(route(who,'POST','/owner/project.git/git-receive-pack','{}'),undefined)
  assert.equal(Boolean(route(who,'POST','/builder/project.git/git-receive-pack','{}')),who===worker)
  assert.equal(Boolean(post(who,api,{head:'builder:candidate',base:'main',title:'work'})),who===worker)
  assert.equal(Boolean(post(who,api+'/8/reviews',{commit_id:verifier.head,event:'APPROVED'})),who===verifier)
  assert.equal(Boolean(post(who,merge,approved)),who===integrator)
  assert.equal(post(who,merge,{...approved,head_commit_id:'2'.repeat(40)}),undefined)
  assert.equal(post(who,merge,{...approved,force:true}),undefined)
  assert.equal(route(who,'GET',api+'/8/../../tokens'),undefined)
  assert.equal(route(who,'GET','https://other.invalid' + api),undefined)
}
const keys = {model:'synthetic-model-key',forge:'synthetic-forge-key'}
async function exchange(statusCode, parts) {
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
      result.headers = {location:'https://other.invalid/'}
      reply(result)
      parts.forEach(part => result.write(part))
      result.end()
    }
    return upstream
  })
  request.end(JSON.stringify({model:'glm-5.4'}))
  await done
  return [response.status, response.read()?.toString()]
}
assert.deepEqual(await exchange(200,['safe']),[200,'safe'])
assert.deepEqual(await exchange(200,['some synthetic-','model-key']),[403,undefined])
assert.deepEqual(await exchange(200,[keys.forge]),[403,undefined])
assert.deepEqual(await exchange(302,['redirect']),[403,undefined])

assert.deepEqual(await exchange(200,['data: {"content":"synthetic-"}\n\ndata: {"content":"model-key"}\n']),[403,undefined])
assert.deepEqual(await exchange(409,[keys.forge]),[409,undefined])
